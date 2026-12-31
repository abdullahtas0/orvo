| Time per frame | 100 separate writes per frame | One cell written per frame | Every cell written per frame |
|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 6.07 ms | 3.64 ms | 19.82 ms |
| orvo (a `state` per cell) | 6.22 ms<br><sub>+0.17 ms</sub> | 3.63 ms<br><sub>-0.01 ms</sub> | 20.89 ms<br><sub>+1.00 ms</sub> |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 6.18 ms<br><sub>+0.14 ms</sub> | 3.55 ms<br><sub>-0.08 ms</sub> | 20.88 ms<br><sub>+1.26 ms</sub> |
| riverpod (a `Notifier` per cell) | 6.64 ms<br><sub>+0.54 ms</sub> | 3.66 ms<br><sub>+0.04 ms</sub> | 25.36 ms<br><sub>+5.66 ms</sub> |
| bloc (one `Cubit` with the list, `BlocSelector`) | 16.54 ms<br><sub>+10.28 ms</sub> | 5.35 ms<br><sub>+1.77 ms</sub> | 22.77 ms<br><sub>+2.73 ms</sub> |

<sub>Small: the time added to Flutter alone, compared within each run, then the median. It can differ from the difference of the two medians shown. AMD EPYC 9V74 80-Core Processor (4 cores), Linux desktop, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_bloc 9.1.4, flutter_riverpod 3.5.0, median of 10 runs, 2026-12-31 ([run](https://github.com/abdullahtas0/orvo/actions/runs/52947156957)).</sub>
