# Satellite lockscreen Linux

A lock screen for GNOME with an analog clock, a month calendar, and live weather and air quality for your city. The installer and the extension are called **Nightstand Lock Screen**.

![Lock screen with an analog clock, month calendar, weather and AQI](screenshots/lockscreen.png)

With another name, colour and size, and the location set by hand:

![The same lock screen showing a blue name and the weather in London](screenshots/fixed-location.png)

## Install

Needs GNOME 50 and python3. It installs for your user only, without sudo.

```bash
bash "Linux Lock Screen.sh"
```

Choose a name to show on the lock screen, its colour and its size. Then log out, log back in and press **Super + L**.

Run it again to change the name, colour or size. To remove it:

```bash
bash "Linux Lock Screen.sh" --uninstall
```

The installer also downloads the [Unblank lock screen](https://extensions.gnome.org/extension/1414/unblank/) extension, if you don't have it, and sets the monitor to stay on for 25 minutes after locking.

## Location

Your city is found automatically from your internet address, and checked again at each weather update (every 15 minutes).

It can be wrong if you use a VPN, or if your internet provider is registered in another city. To set the place yourself, change `FIXED_PLACE` in the script, then run it again and log out and back in:

```js
const FIXED_PLACE = {name: 'London', latitude: 51.5074, longitude: -0.1278};
```

## Privacy

- [GeoJS](https://www.geojs.io/) sees your internet address, to find your city. It is not contacted if you set `FIXED_PLACE`.
- [Open-Meteo](https://open-meteo.com/) sees your internet address and the approximate location, to send the weather and air quality.
- The name you choose stays on your computer.

This lookup does not use GNOME's Location Services, so turning those off does not stop it.

## Credits

Designed and crafted by Ravi Saini. Look inspired by taclab/nightstand-clock. Weather and air quality data by [Open-Meteo](https://open-meteo.com/).
