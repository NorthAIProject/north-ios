# App icon

The icon is the Rumosol emblem, an open ring turning toward a gold sun, on a
dark navy plate. The sources are in the brand kit,
`marketing/assets/rumosol-kit` in the workspace; don't edit the copies here.

| File | Appearance |
|------|------------|
| `icon-light.svg` | Default. The same dark plate: the ivory plate loses the ring at 29 pt. |
| `icon-dark.svg` | iOS dark icons. |
| `icon-tinted.svg` | iOS tinted icons. Greyscale mark on black; the system tints it. |

The PNGs in `khepri/Assets.xcassets/AppIcon.appiconset` are the kit's own
renders (`AppIcon-dark.png` fills both the light and the dark slot). App Store
icons must not carry an alpha channel.

The same emblem is the in-app mark (`NorthKit` `Brand.xcassets`: `KhepriMark`,
detailed, and `KhepriMarkSmall` for small sizes) and the launch screen
(`LaunchMark` on `LaunchBackground` in the app's asset catalog, set in
`Config/Info.plist` under `UILaunchScreen`). The imagesets keep their old names.

`legacy-scarab-mark.svg` is the icon approved on 2026-09-24, kept for history.
