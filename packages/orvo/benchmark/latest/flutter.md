| Time per frame | 100 separate writes per frame | One cell written per frame | Every cell written per frame |
|---|---|---|---|
| Flutter alone (a `ValueNotifier` per cell) | 7.60 ms | 4.28 ms | 22.42 ms |
| orvo (a `state` per cell) | 7.57 ms<br><sub>+0.02 ms</sub> | 4.23 ms<br><sub>-0.02 ms</sub> | 22.97 ms<br><sub>+0.48 ms</sub> |
| bloc (a `Cubit` per cell, `BlocBuilder`) | 7.71 ms<br><sub>+0.05 ms</sub> | 4.22 ms<br><sub>-0.06 ms</sub> | 23.46 ms<br><sub>+0.88 ms</sub> |
| riverpod (a `Notifier` per cell) | 8.10 ms<br><sub>+0.54 ms</sub> | 4.28 ms<br><sub>+0.02 ms</sub> | 27.20 ms<br><sub>+4.64 ms</sub> |
| bloc (one `Cubit` with the list, `BlocSelector`) | 92.26 ms<br><sub>+84.70 ms</sub> | 5.62 ms<br><sub>+1.29 ms</sub> | 24.29 ms<br><sub>+1.89 ms</sub> |

<sub>Small: the time added to Flutter alone, compared within each run, then the median. It can differ from the difference of the two medians shown. Intel(R) Xeon(R) Platinum 8370C CPU @ 2.80GHz (4 cores), Linux desktop, profile mode, Flutter 3.50.4, orvo 1.13.0, flutter_bloc 9.1.4, flutter_riverpod 3.5.0, median of 10 runs, 2027-01-01 ([run](https://github.com/abdullahtas0/orvo/actions/runs/53063062664)).</sub>
