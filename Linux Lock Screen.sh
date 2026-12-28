#!/usr/bin/env bash
# Nightstand Lock Screen - installer
# Designed & crafted by Ravi Saini
#
#   Install, or change the name, colour or size:   bash install.sh
#   Remove:                                        bash install.sh --uninstall
#
# Installs for the current user only. No sudo needed.
set -euo pipefail

UUID='nightstand-lock@local'
UNBLANK='unblank@sun.wxg@gmail.com'
TITLE='Nightstand Lock Screen'
SUPPORTED='50'
EXTENSIONS="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/nightstand-lock"

have() { command -v "$1" >/dev/null 2>&1; }
popup() { have zenity && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; }
say() {
    printf '%s\n' "$1"
    if popup; then zenity --info --no-markup --width=420 --title="$TITLE" --text="$1" 2>/dev/null || true; fi
}
fail() {
    printf 'Error: %s\n' "$1" >&2
    if popup; then zenity --error --no-markup --width=420 --title="$TITLE" --text="$1" 2>/dev/null || true; fi
    exit 1
}

# set_enabled on|off UUID...   (keeps every other extension as it is)
set_enabled() {
    python3 - "$@" <<'PY'
import ast, subprocess, sys
def get(key):
    text = subprocess.check_output(['gsettings', 'get', 'org.gnome.shell', key], text=True).strip()
    return ast.literal_eval(text.removeprefix('@as '))
def put(key, value):
    subprocess.check_call(['gsettings', 'set', 'org.gnome.shell', key, str(value)])
on, uuids = sys.argv[1] == 'on', sys.argv[2:]
enabled = [u for u in get('enabled-extensions') if on or u not in uuids]
if on:
    enabled += [u for u in uuids if u not in enabled]
    put('disabled-extensions', [u for u in get('disabled-extensions') if u not in uuids])
put('enabled-extensions', enabled)
PY
}

[ "$(id -u)" -ne 0 ] || fail 'Please run this without sudo.'
have python3 || fail 'python3 is needed. Please install it and try again.'
have gnome-shell || fail 'This works only on the GNOME desktop.'

if [ "${1:-}" = '--uninstall' ]; then
    set_enabled off "$UUID"
    rm -rf -- "${EXTENSIONS:?}/$UUID"
    rm -f -- "$CONFIG/name"
    say 'Nightstand Lock Screen was removed. Log out and back in to finish.

The "Unblank lock screen" extension was left installed. You can remove it in the Extensions app.'
    exit 0
fi

VERSION="$(gnome-shell --version | grep -oE '[0-9]+' | head -n 1)"
[ "$VERSION" = "$SUPPORTED" ] ||
    fail "This version supports GNOME $SUPPORTED only. This computer has GNOME $VERSION."

# ---- Ask for the name, its colour and its size -------------------------------
COLOURS=(Violet Indigo Blue Green Yellow Orange Red)   # VIBGYOR
SIZES=(Small Medium Large 'Extra large')
{ read -r OLD; read -r OLD_COLOUR; read -r OLD_SIZE; } 2>/dev/null < "$CONFIG/name" || true
OLD="${OLD:-}"

cancelled() { echo 'Cancelled. Nothing was changed.'; exit 0; }

# choose QUESTION HEADER CURRENT OPTION...   (prints the chosen option)
choose() {
    local question="$1" header="$2" current="$3" option rows=() i=1 answer
    shift 3
    if popup; then
        for option in "$@"; do
            if [ "$option" = "$current" ]; then rows+=(TRUE "$option"); else rows+=(FALSE "$option"); fi
        done
        zenity --list --radiolist --width=360 --height=470 --title="$TITLE" --text="$question" \
            --column='' --column="$header" "${rows[@]}" 2>/dev/null
        return
    fi
    printf '\n%s\n' "$question" >&2
    for option in "$@"; do printf '  %d) %s\n' "$i" "$option" >&2; i=$((i + 1)); done
    read -r -p "Number [$current]: " answer || return 1
    if [[ "$answer" =~ ^[1-9]$ ]] && [ "$answer" -le $# ]; then
        printf '%s\n' "${!answer}"
    else
        printf '%s\n' "$current"
    fi
}
# known CURRENT DEFAULT OPTION...   (CURRENT if it is an option, else DEFAULT)
known() {
    local current="$1" default="$2" option
    shift 2
    for option in "$@"; do [ "$option" != "$current" ] || default="$current"; done
    printf '%s\n' "$default"
}
COLOUR="$(known "${OLD_COLOUR:-}" Yellow "${COLOURS[@]}")"
SIZE="$(known "${OLD_SIZE:-}" Medium "${SIZES[@]}")"

QUESTION='Name to show at the top right of the lock screen, for example your name or this computer'"'"'s name.

Leave it empty to show nothing.'
if popup; then
    NAME="$(zenity --entry --width=420 --title="$TITLE" --text="$QUESTION" \
        --entry-text="$OLD" 2>/dev/null)" || cancelled
elif [ -t 0 ]; then
    printf '%s\n' "$QUESTION"
    read -r -p 'Name: ' NAME || cancelled
else
    fail 'Could not ask for a name. Please run this from a terminal: bash install.sh'
fi
if [ -n "${NAME//[[:space:]]/}" ]; then
    # An empty answer means OK was pressed with nothing selected.
    PICK="$(choose 'Colour of the name' Colour "$COLOUR" "${COLOURS[@]}")" || cancelled
    COLOUR="${PICK:-$COLOUR}"
    PICK="$(choose 'Size of the name' Size "$SIZE" "${SIZES[@]}")" || cancelled
    SIZE="${PICK:-$SIZE}"
fi

# ---- Install the lock screen ------------------------------------------------
mkdir -p "$EXTENSIONS/$UUID" "$CONFIG"
printf '%s\n' "$NAME" "$COLOUR" "$SIZE" > "$CONFIG/name"

cat > "$EXTENSIONS/$UUID/metadata.json" <<'NIGHTSTAND_FILE'
{
  "uuid": "nightstand-lock@local",
  "name": "Nightstand Lock Screen",
  "description": "Analog clock on the left and month calendar on the right of the lock screen, with live weather and AQI for your city below. Look inspired by taclab/nightstand-clock.",
  "shell-version": ["50"],
  "session-modes": ["user", "unlock-dialog"],
  "version-name": "1.8"
}
NIGHTSTAND_FILE

cat > "$EXTENSIONS/$UUID/extension.js" <<'NIGHTSTAND_FILE'
import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Pango from 'gi://Pango';
import PangoCairo from 'gi://PangoCairo';
import Shell from 'gi://Shell';
import St from 'gi://St';
import Cairo from 'cairo';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {UnlockDialog} from 'resource:///org/gnome/shell/ui/unlockDialog.js';
import {Extension, InjectionManager} from 'resource:///org/gnome/shell/extensions/extension.js';

import {WeatherService, WeatherStrip} from './weather.js';

// ---- Easy things to change -------------------------------------------------
const FONT = 'Inter, Adwaita Sans, Ubuntu Sans, Sans';
const WHITE = [1, 1, 1];
const DIM = [0.39, 0.39, 0.40];
const RED = [1, 0.23, 0.19];       // month name and today's circle
const ORANGE = [1, 0.62, 0.04];    // centre of the clock
const CREDIT = 'Designed & crafted by Ravi Saini';
const CREDIT_FONT = 'Z003, cursive';
const FILL = 0.92;                 // share of the screen the design may use
const STRIP = 0.11;                // share of the height for the weather strip
// ----------------------------------------------------------------------------

// Both halves are drawn on a 480 x 480 grid and scaled to the screen.
const GRID = 480;
const MONTH_SIZE = 37;

// Choices offered by the installer. The colours are bright shades of VIBGYOR,
// so that all of them can be read on black.
const NAME_COLORS = {
    Violet: [0.78, 0.45, 1],
    Indigo: [0.49, 0.44, 1],
    Blue: [0.20, 0.62, 1],
    Green: [0.20, 0.82, 0.35],
    Yellow: [1, 0.84, 0.04],
    Orange: [1, 0.58, 0],
    Red: [1, 0.27, 0.23],
};
const NAME_SIZES = {
    'Small': 14,
    'Medium': MONTH_SIZE / 2,
    'Large': 24,
    'Extra large': 30,
};

// The name, colour and size chosen in the installer. Read at every lock, so changes show
// up without logging out.
function readName() {
    try {
        const path = GLib.build_filenamev([GLib.get_user_config_dir(), 'nightstand-lock', 'name']);
        const [, bytes] = GLib.file_get_contents(path);
        const [text, color, size] = new TextDecoder().decode(bytes).split('\n').map(s => s.trim());
        return {
            text,
            color: NAME_COLORS[color] ?? NAME_COLORS.Yellow,
            size: NAME_SIZES[size] ?? NAME_SIZES.Medium,
        };
    } catch {
        return {text: ''};
    }
}

// align: 0 = x is the left edge, 0.5 = the centre, 1 = the right edge.
// Text wider than maxWidth is made to fit. Returns the width.
function drawText(cr, text, x, y, size, color, {bold = false, align = 0.5, maxWidth = 0} = {}) {
    const layout = PangoCairo.create_layout(cr);
    const font = Pango.FontDescription.from_string(FONT);
    font.set_absolute_size(size * Pango.SCALE);
    font.set_weight(bold ? Pango.Weight.SEMIBOLD : Pango.Weight.MEDIUM);
    layout.set_font_description(font);
    layout.set_text(text, -1);
    // Too wide: shrink down to the smallest size first, then cut off with "...".
    while (maxWidth && size > NAME_SIZES.Small && layout.get_pixel_size()[0] > maxWidth) {
        size = Math.max(size - 1, NAME_SIZES.Small);
        font.set_absolute_size(size * Pango.SCALE);
        layout.set_font_description(font);
    }
    if (maxWidth && layout.get_pixel_size()[0] > maxWidth) {
        layout.set_ellipsize(Pango.EllipsizeMode.END);
        layout.set_width(maxWidth * Pango.SCALE);
    }
    const [width, height] = layout.get_pixel_size();
    cr.setSourceRGB(...color);
    cr.moveTo(x - width * align, y - height / 2);
    PangoCairo.show_layout(cr, layout);
    return width;
}

function drawLine(cr, angle, from, to, width, color, cap = Cairo.LineCap.BUTT) {
    const dx = Math.sin(angle);
    const dy = -Math.cos(angle);
    cr.setSourceRGB(...color);
    cr.setLineWidth(width);
    cr.setLineCap(cap);
    cr.moveTo(dx * from, dy * from);
    cr.lineTo(dx * to, dy * to);
    cr.stroke();
}

function drawDisc(cr, x, y, radius, color) {
    cr.setSourceRGB(...color);
    cr.arc(x, y, radius, 0, 2 * Math.PI);
    cr.fill();
}

function drawClock(cr, now) {
    cr.translate(GRID / 2, GRID / 2);

    // Ticks end on a square, like the original's square dial.
    for (let i = 0; i < 60; i++) {
        const angle = i * Math.PI / 30;
        const edge = 217 / Math.max(Math.abs(Math.sin(angle)), Math.abs(Math.cos(angle)));
        if (i % 15 === 0)
            drawLine(cr, angle, edge - 29, edge, 7, WHITE);
        else if (i % 5 === 0)
            drawLine(cr, angle, edge - 53, edge, 7, WHITE);
        else
            drawLine(cr, angle, edge - 18, edge, 3, DIM);
    }

    drawText(cr, '12', 0, -130, 82, WHITE, {bold: true});
    drawText(cr, '3', 131, 0, 82, WHITE, {bold: true});
    drawText(cr, '6', 0, 130, 82, WHITE, {bold: true});
    drawText(cr, '9', -131, 0, 82, WHITE, {bold: true});

    const seconds = now.getSeconds();
    const minutes = now.getMinutes() + seconds / 60;
    const hours = now.getHours() % 12 + minutes / 60;
    for (const [angle, length] of [
        [hours * Math.PI / 6, 108],
        [minutes * Math.PI / 30, 175],
    ]) {
        drawLine(cr, angle, 0, 30, 4, WHITE);
        drawLine(cr, angle, 28, length, 11, WHITE, Cairo.LineCap.ROUND);
    }
    drawDisc(cr, 0, 0, 10, WHITE);
    drawDisc(cr, 0, 0, 7.5, ORANGE);
    drawDisc(cr, 0, 0, 3, [0, 0, 0]);
}

function drawCalendar(cr, now, name) {
    const year = now.getFullYear();
    const month = now.getMonth();
    const weekStart = Shell.util_get_week_start();
    const offset = (new Date(year, month, 1).getDay() - weekStart + 7) % 7;
    const days = new Date(year, month + 1, 0).getDate();
    const rowStep = Math.ceil((offset + days) / 7) > 5 ? 51 : 62;
    const columnX = column => 42 + column * 63;
    const isWeekend = column => [0, 6].includes((column + weekStart) % 7);

    const monthName = now.toLocaleDateString(undefined, {month: 'long'}).toLocaleUpperCase();
    const monthWidth = drawText(cr, monthName, 29, 49, MONTH_SIZE, RED, {align: 0});
    if (name.text) {
        const right = 440;
        drawText(cr, name.text, right, 49, name.size, name.color,
            {align: 1, maxWidth: Math.floor(right - 29 - monthWidth - 16)});
    }

    for (let column = 0; column < 7; column++) {
        // 1 January 2023 was a Sunday.
        const day = new Date(2023, 0, 1 + column + weekStart);
        const letter = day.toLocaleDateString(undefined, {weekday: 'narrow'});
        drawText(cr, letter, columnX(column), 117, 27,
            isWeekend(column) ? DIM : WHITE, {bold: true});
    }

    for (let day = 1; day <= days; day++) {
        const cell = offset + day - 1;
        const column = cell % 7;
        const x = columnX(column);
        const y = 178 + Math.floor(cell / 7) * rowStep;
        const today = day === now.getDate();
        if (today)
            drawDisc(cr, x, y, 24.5, RED);
        drawText(cr, `${day}`, x, y, 30,
            today || !isWeekend(column) ? WHITE : DIM, {bold: today});
    }
}

const NightstandView = GObject.registerClass(
class NightstandView extends St.Widget {
    _init(dialog, weather) {
        super._init({style: 'background-color: black;', clip_to_allocation: true});

        this._content = new Clutter.Actor();
        this.add_child(this._content);
        this._clockArea = this._addArea(drawClock);
        const name = readName();
        this._calendarArea = this._addArea((cr, now) => drawCalendar(cr, now, name));
        this._strip = new WeatherStrip(weather, FONT);
        this._content.add_child(this._strip);
        this._credit = new St.Label({text: CREDIT});
        this._creditRow = new St.Bin({child: this._credit, x_align: Clutter.ActorAlign.CENTER});
        this._content.add_child(this._creditRow);

        // Show our view while the clock page is up, fade to the password prompt.
        const adjustment = dialog._adjustment;
        const syncProgress = () => {
            const shown = 1 - Math.min(Math.max(adjustment.value, 0), 1);
            this.opacity = Math.round(255 * shown);
            this.visible = shown > 0;
        };
        adjustment.connectObject('notify::value', syncProgress, this);
        syncProgress();

        // Follow the burn-in shift of the "Unblank lock screen" extension,
        // which moves the box that holds GNOME's own clock.
        const box = dialog._stack.get_parent();
        for (const property of ['translation-x', 'translation-y'])
            box.bind_property(property, this._content, property, GObject.BindingFlags.SYNC_CREATE);

        Main.layoutManager.connectObject('monitors-changed', () => this._relayout(), this);
        this._relayout();

        this._scheduleTick();
        this.connect('destroy', () => {
            GLib.source_remove(this._tickId);
            this._tickId = 0;
        });
    }

    _addArea(draw) {
        const area = new St.DrawingArea();
        area.connect('repaint', () => {
            const cr = area.get_context();
            const [width] = area.get_surface_size();
            cr.scale(width / GRID, width / GRID);
            draw(cr, new Date());
            cr.$dispose();
        });
        this._content.add_child(area);
        return area;
    }

    _relayout() {
        const monitor = Main.layoutManager.primaryMonitor;
        if (!monitor)
            return;
        const {x, y, width, height} = monitor;
        this.set_position(x, y);
        this.set_size(width, height);

        const landscape = width >= height;
        const strip = Math.floor(height * STRIP);
        const usable = height * 0.96 - strip;
        const size = Math.floor(landscape
            ? Math.min(width * FILL / 2, usable)
            : Math.min(width * FILL, usable / 2));
        const left = Math.floor((width - (landscape ? 2 * size : size)) / 2);
        const tall = landscape ? size : 2 * size;
        const top = Math.floor((height - tall - strip) / 2);
        this._clockArea.set_size(size, size);
        this._clockArea.set_position(left, top);
        this._calendarArea.set_size(size, size);
        this._calendarArea.set_position(
            landscape ? left + size : left, landscape ? top : top + size);
        this._strip.set_position(Math.floor(width * (1 - FILL) / 2), top + tall);
        this._strip.set_size(Math.floor(width * FILL), strip);
        this._strip.setHeight(strip);

        const {scaleFactor} = St.ThemeContext.get_for_stage(global.stage);
        const creditSize = Math.round(height * 0.022 / scaleFactor);
        this._credit.style = `font-family: ${CREDIT_FONT}; font-size: ${creditSize}px; ` +
            'font-style: italic; font-weight: 500; color: #8e8e94;';
        this._creditRow.set_position(0, Math.floor(height * 0.955));
        this._creditRow.set_width(width);
    }

    // Tick just after each full second, so the hand stays in step.
    _scheduleTick() {
        const delay = 1005 - Date.now() % 1000;
        this._tickId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, delay, () => {
            this._clockArea.queue_repaint();
            // Once a minute, so readings that got too old are taken down.
            if (new Date().getSeconds() === 0)
                this._strip.update();
            const today = new Date().toDateString();
            if (today !== this._drawnDay) {
                this._drawnDay = today;
                this._calendarArea.queue_repaint();
            }
            this._scheduleTick();
            return GLib.SOURCE_REMOVE;
        });
    }
});

// Runs in the unlock-dialog session mode because its whole purpose is to
// change how the lock screen looks. It never touches the password prompt.
export default class NightstandLockExtension extends Extension {
    enable() {
        this._weather = new WeatherService();
        this._injections = new InjectionManager();
        const attach = dialog => this._attach(dialog);
        this._injections.overrideMethod(UnlockDialog.prototype, 'open', original => {
            return function (...args) {
                try {
                    attach(this);
                } catch (e) {
                    // Never let a drawing problem get in the way of locking.
                    console.error('nightstand-lock:', e);
                }
                return original.apply(this, args);
            };
        });

        if (Main.screenShield?._dialog)
            this._attach(Main.screenShield._dialog);
    }

    _attach(dialog) {
        if (this._view)
            return;
        const view = new NightstandView(dialog, this._weather);
        dialog.insert_child_above(view, dialog._backgroundGroup);
        dialog._clock.get_children().forEach(child => child.hide());
        view.connect('destroy', () => (this._view = null));
        this._view = view;
    }

    disable() {
        this._injections.clear();
        this._injections = null;
        if (this._view) {
            this._view.destroy();
            Main.screenShield?._dialog?._clock.get_children().forEach(child => child.show());
        }
        this._weather.destroy();
        this._weather = null;
    }
}
NIGHTSTAND_FILE

cat > "$EXTENSIONS/$UUID/weather.js" <<'NIGHTSTAND_FILE'
import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Soup from 'gi://Soup?version=3.0';
import St from 'gi://St';

// ---- Easy things to change -------------------------------------------------
// null finds your city from your internet address. If that is wrong (a VPN, or
// some internet providers), set it here, for example:
// {name: 'London', latitude: 51.5074, longitude: -0.1278}
const FIXED_PLACE = null;
const REFRESH_SECONDS = 15 * 60;
// ----------------------------------------------------------------------------
const RETRY_SECONDS = 2 * 60;
const STALE_MS = 2 * 60 * 60 * 1000;

const LOCATE_URL = 'https://get.geojs.io/v1/ip/geo.json';
const whereQuery = ({latitude, longitude}) =>
    `latitude=${latitude}&longitude=${longitude}&timeformat=unixtime&timezone=auto`;
const weatherUrl = place =>
    `https://api.open-meteo.com/v1/forecast?${whereQuery(place)}&forecast_days=1` +
    '&current=temperature_2m,relative_humidity_2m,weather_code,is_day' +
    '&daily=temperature_2m_max,temperature_2m_min';
const airUrl = place =>
    `https://air-quality-api.open-meteo.com/v1/air-quality?${whereQuery(place)}&current=us_aqi,pm2_5`;

const AQI_LEVELS = [
    [50, 'Good', '#34c759'],
    [100, 'Moderate', '#ffd60a'],
    [150, 'Unhealthy for some', '#ff9f0a'],
    [200, 'Unhealthy', '#ff453a'],
    [300, 'Very unhealthy', '#bf5af2'],
    [Infinity, 'Hazardous', '#d0405f'],
];

// WMO weather codes, as [highest code, text, icon].
const CONDITIONS = [
    [0, 'Clear', 'weather-clear'],
    [2, 'Partly cloudy', 'weather-few-clouds'],
    [3, 'Overcast', 'weather-overcast'],
    [48, 'Fog', 'weather-fog'],
    [57, 'Drizzle', 'weather-showers-scattered'],
    [67, 'Rain', 'weather-showers'],
    [77, 'Snow', 'weather-snow'],
    [82, 'Showers', 'weather-showers'],
    [86, 'Snow showers', 'weather-snow'],
    [Infinity, 'Thunderstorm', 'weather-storm'],
];

export class WeatherService {
    constructor() {
        this.place = FIXED_PLACE;
        this.weather = null;
        this.air = null;
        this.onChanged = null;
        this._session = new Soup.Session({timeout: 20, user_agent: 'nightstand-lock'});
        this._cancellable = new Gio.Cancellable();
        this._timerId = 0;
        this._refresh();
    }

    async _fetch(url) {
        const message = Soup.Message.new('GET', url);
        const bytes = await new Promise((resolve, reject) => {
            this._session.send_and_read_async(message, GLib.PRIORITY_DEFAULT,
                this._cancellable, (session, result) => {
                    try {
                        resolve(session.send_and_read_finish(result));
                    } catch (e) {
                        reject(e);
                    }
                });
        });
        if (message.get_status() !== Soup.Status.OK)
            throw new Error(`HTTP ${message.get_status()}`);
        return JSON.parse(new TextDecoder().decode(bytes.get_data()));
    }

    // Asked again at every refresh, so that it follows a laptop that travels.
    async _locate() {
        if (FIXED_PLACE)
            return;
        const found = await this._fetch(LOCATE_URL);
        // Rounded to about 1 km. The lookup is no more exact than a city anyway.
        const latitude = Math.round(parseFloat(found.latitude) * 100) / 100;
        const longitude = Math.round(parseFloat(found.longitude) * 100) / 100;
        if (!Number.isFinite(latitude) || !Number.isFinite(longitude))
            throw new Error('no location found');
        if (latitude !== this.place?.latitude || longitude !== this.place?.longitude) {
            // Never show the old city's readings under the new city's name.
            this.weather = null;
            this.air = null;
        }
        const name = found.city || found.region || found.country || 'Your area';
        this.place = {name, latitude, longitude};
    }

    async _refresh() {
        let located = true;
        try {
            await this._locate();
        } catch (e) {
            // Keep using the last known place, if there is one.
            located = false;
            if (!this._cancellable.is_cancelled())
                console.warn(`nightstand-lock: location lookup failed: ${e}`);
        }
        if (this._cancellable.is_cancelled())
            return;

        const [weather, air] = await Promise.allSettled(this.place
            ? [this._fetch(weatherUrl(this.place)), this._fetch(airUrl(this.place))]
            : [Promise.reject(new Error('no location')), Promise.reject(new Error('no location'))]);
        if (this._cancellable.is_cancelled())
            return;

        if (weather.status === 'fulfilled')
            this.weather = weather.value;
        if (air.status === 'fulfilled')
            this.air = air.value;
        const updated = weather.status === 'fulfilled' && air.status === 'fulfilled';
        const ok = located && updated;
        if (!updated)
            console.warn(`nightstand-lock: update failed: ${weather.reason ?? air.reason}`);

        this._timerId = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT,
            ok ? REFRESH_SECONDS : RETRY_SECONDS, () => {
                this._timerId = 0;
                this._refresh();
                return GLib.SOURCE_REMOVE;
            });
        this.onChanged?.();
    }

    destroy() {
        this.onChanged = null;
        this._cancellable.cancel();
        if (this._timerId)
            GLib.source_remove(this._timerId);
        this._timerId = 0;
    }
}

export const WeatherStrip = GObject.registerClass(
class WeatherStrip extends St.BoxLayout {
    _init(service, font) {
        super._init();
        this._service = service;
        this._font = font;
        this._icon = new St.Icon({y_align: Clutter.ActorAlign.CENTER});
        this._place = this._addColumn();
        this._weather = this._addColumn(this._icon);
        this._air = this._addColumn();

        service.onChanged = () => this.update();
        this.connect('destroy', () => (service.onChanged = null));
    }

    _addColumn(icon = null) {
        const column = new St.BoxLayout({
            x_expand: true,
            x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.CENTER,
        });
        if (icon)
            column.add_child(icon);
        const lines = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL});
        const big = new St.Label();
        const small = new St.Label();
        lines.add_child(big);
        lines.add_child(small);
        column.add_child(lines);
        this.add_child(column);
        return {big, small};
    }

    setHeight(height) {
        const {scaleFactor} = St.ThemeContext.get_for_stage(global.stage);
        this._unit = height / 100 / scaleFactor;
        this._icon.icon_size = Math.round(60 * this._unit);
        this._icon.style = `color: white; margin-right: ${Math.round(16 * this._unit)}px;`;
        this.update();
    }

    _setLine(label, text, size, color, weight) {
        label.text = text;
        label.style = `font-family: ${this._font}; font-size: ${Math.round(size * this._unit)}px; ` +
            `font-weight: ${weight}; color: ${color};`;
    }

    _setColumn(column, big, small, color = 'white') {
        this._setLine(column.big, big, 38, color, 600);
        this._setLine(column.small, small, 21, '#a0a0a5', 500);
    }

    // Old readings are not shown as if they were live.
    _fresh(data) {
        return data?.current && Date.now() - data.current.time * 1000 < STALE_MS
            ? data : null;
    }

    update() {
        const weather = this._fresh(this._service.weather);
        const air = this._fresh(this._service.air);

        const time = weather ?? air;
        const stamp = time && new Date(time.current.time * 1000)
            .toLocaleTimeString(undefined, {hour: 'numeric', minute: '2-digit'});
        this._setColumn(this._place, this._service.place?.name ?? 'Finding location',
            stamp ? `As of ${stamp}` : 'Waiting for internet');

        this._icon.visible = !!weather;
        if (weather) {
            const now = weather.current;
            const [, text, icon] = CONDITIONS.find(([max]) => now.weather_code <= max);
            const night = !now.is_day && now.weather_code <= 2 ? '-night' : '';
            this._icon.icon_name = `${icon}${night}-symbolic`;
            const high = Math.round(weather.daily.temperature_2m_max[0]);
            const low = Math.round(weather.daily.temperature_2m_min[0]);
            this._setColumn(this._weather, `${Math.round(now.temperature_2m)}°C  ${text}`,
                `High ${high}°  Low ${low}°  Humidity ${Math.round(now.relative_humidity_2m)}%`);
        } else {
            this._setColumn(this._weather, '--°C', 'Weather unavailable');
        }

        const aqi = air?.current.us_aqi;
        if (Number.isFinite(aqi)) {
            const [, text, color] = AQI_LEVELS.find(([max]) => aqi <= max);
            this._setColumn(this._air, `AQI ${Math.round(aqi)}`,
                `${text}  PM2.5 ${Math.round(air.current.pm2_5)} µg/m³`, color);
        } else {
            this._setColumn(this._air, 'AQI --', 'Air quality unavailable');
        }
    }
});
NIGHTSTAND_FILE

# ---- Unblank keeps the monitor on while locked (from extensions.gnome.org) ---
NOTE=''
if [ ! -d "$EXTENSIONS/$UNBLANK" ]; then
    echo 'Downloading "Unblank lock screen"...'
    TMP="$(mktemp -d)"
    trap 'rm -rf -- "${TMP:?}"' EXIT
    if python3 - "$UNBLANK" "$VERSION" "$TMP/unblank.zip" <<'PY' && gnome-extensions install --force "$TMP/unblank.zip"
import json, sys, urllib.parse, urllib.request
uuid, version, target = sys.argv[1:]
site = 'https://extensions.gnome.org'
query = urllib.parse.urlencode({'uuid': uuid, 'shell_version': version})
try:
    with urllib.request.urlopen(f'{site}/extension-info/?{query}', timeout=30) as reply:
        path = json.load(reply)['download_url']
    with urllib.request.urlopen(site + path, timeout=30) as reply, open(target, 'wb') as out:
        out.write(reply.read())
except Exception as error:
    sys.exit(f'Download failed: {error}')
PY
    then
        # Monitor off 25 minutes after locking, instead of never.
        gsettings --schemadir "$EXTENSIONS/$UNBLANK/schemas" \
            set org.gnome.shell.extensions.unblank time 1500 || true
    else
        NOTE='

Note: "Unblank lock screen" could not be downloaded, so the monitor will turn off soon after locking. Run this installer again when you are online.'
    fi
fi

if [ -d "$EXTENSIONS/$UNBLANK" ]; then set_enabled on "$UUID" "$UNBLANK"; else set_enabled on "$UUID"; fi
gsettings set org.gnome.shell disable-user-extensions false

say "Installed. Save your work, then log out and back in. Press Super + L to see your new lock screen.

To change the name, colour or size later, run this installer again.$NOTE"
