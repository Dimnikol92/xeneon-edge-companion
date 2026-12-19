# Mac Studio USB power sensors

Tested on one Apple M2 Max Mac Studio with a USB-C XENEON EDGE, an iPhone and a USB-A mouse receiver. The observations support four groups across eight physical ports. Validate other models independently.

| Physical group | Power (W) | Current (A) | Evidence |
| --- | --- | --- | --- |
| Rear Thunderbolt pair containing the XENEON | `PU1C` | `IU1C` | Brightness sweep and simultaneous phone charging |
| Other rear Thunderbolt pair | `PU2C` | `IU2C` | Phone charged on each port |
| Both front USB-C ports | `PU3C` | `IU3C` | Phone charged on each port |
| Both rear USB-A ports | `PUAC` | `IUAC` | Same receiver moved between ports |

Across the rear Thunderbolt row, moving from the outer edge of the chassis toward the center, the observed order was PU2C, PU2C, PU1C, PU1C. The XENEON occupied the innermost port. PU4C stayed at zero during the brightness and front-port tests. Its purpose is unknown.

## Reproduce the measurements

Run from the repository root with other devices and workloads steady. Each sample reports the median of up to ten readings taken half a second apart. Snapshot mode omits zero values.

```sh
./scripts/power-probe.sh display
./scripts/power-probe.sh snapshot | grep -E '^(PU|IU|PSTR)'
```

For the display test follow the prompts. For port tests take separate snapshots before connecting a device, after its load settles, and after disconnecting it. Compare each group with its own baseline.

| Test | Sensor | Before | During | After |
| --- | --- | ---: | ---: | ---: |
| XENEON minimum, maximum, minimum brightness | PU1C (W) | 2.9654 | 7.9291 | 2.9649 |
| Front right, phone disconnected, charging, disconnected | PU3C (W) | 0.0461 | 10.6277 | 0.0465 |
| Front left, same sequence | PU3C (W) | 0.0462 | 11.0653 | 0.0463 |
| Receiver in one rear USB-A port, removed, in other port | PUAC (W) | 0.1231 | 0.0331 | 0.1235 |
| Same receiver sequence | IUAC (A) | 0.0236 | 0.0063 | 0.0237 |

With the display held steady, moving the phone through the three free rear ports from outside inward gave these paired readings.

| Phone position | PU2C (W) | PU1C (W) |
| --- | ---: | ---: |
| Outermost | 10.9662 | 3.1235 |
| Second | 10.7748 | 3.1254 |
| Next to display | 0.0490 | 13.3998 |

## Widget interpretation

- Label each reading by port group. The display and phone together registered 13.40 W on PU1C. A device name alone would misattribute the combined load.
- Rear TB combines PU1C and PU2C before rounding. If either is missing, show a dash. Rear USB-A and Front USB-C each use their own group.
- Display the raw group total. The USB-A receiver added about 90 mW above the 33.1 mW disconnected reading. A small positive reading alone cannot identify a connected device.
- PSTR rose with USB loads. Treat it as the system total and avoid adding USB power again. Subtracting the four groups gives an estimated remainder that includes other hardware and conversion losses. Hide the estimate if any required reading is missing.
- The CPU workload changed several sensors together. These tests do not establish an isolated CPU power reading.
