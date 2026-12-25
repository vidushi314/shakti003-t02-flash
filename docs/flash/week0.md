# Week 0: Setup

## Tool versions
~~~
Yosys 0.52 (git sha1 fee39a3284c90249e1d9684cf6944ffbbcbb8f90)
"nextpnr-ice40" -- Next Generation Place and Route (Version 0.9-3)
Icarus Verilog version 12.0 (stable) ()
riscv64-unknown-elf-gcc (14.2.0+19) 14.2.0
~~~

## Utilisation report (FM Kit SoC, iCE40 UP5K)
~~~
Info: Device utilisation:
Info: 	         ICESTORM_LC:    4421/   5280    83%
Info: 	        ICESTORM_RAM:      20/     30    66%
Info: 	               SB_IO:      31/     96    32%
Info: 	               SB_GB:       7/      8    87%
Info: 	        ICESTORM_PLL:       0/      1     0%
Info: 	         SB_WARMBOOT:       0/      1     0%
Info: 	        ICESTORM_DSP:       0/      8     0%
Info: 	      ICESTORM_HFOSC:       1/      1   100%
Info: 	      ICESTORM_LFOSC:       0/      1     0%
Info: 	              SB_I2C:       0/      2     0%
Info: 	              SB_SPI:       0/      2     0%
Info: 	              IO_I3C:       0/      2     0%
Info: 	         SB_LEDDA_IP:       0/      1     0%
Info: 	         SB_RGBA_DRV:       1/      1   100%
Info: Max frequency for clock 'core_clk': 13.83 MHz (PASS at 12.00 MHz)
~~~

## Board running
The board printed "hello" over UART at 115200 baud.

![Board running](week0_board.jpg)
