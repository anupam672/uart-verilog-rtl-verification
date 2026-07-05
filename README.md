# UART Transmitter/Receiver — RTL Design & Verification

A UART (Universal Asynchronous Receiver/Transmitter) implementation in Verilog, featuring a parameterizable baud rate, a synchronized receiver, and a rigorous self-checking testbench.

## Overview

This project implements the two halves of a standard UART link:
- **`uart_tx.v`** — Transmitter: serializes an 8-bit byte into a UART frame (1 start bit, 8 data bits, 1 stop bit)
- **`uart_rx.v`** — Receiver: detects incoming frames, synchronizes the asynchronous serial line to the local clock, and deserializes the byte
- **`uart_tb.v`** — A self-checking testbench that verifies TX and RX together in simulation

## Design Details

- **Baud rate generation:** both modules compute `CLKS_PER_BIT = CLK_FREQ / BAUD_RATE` as a parameter, so the design works at any clock frequency / baud rate combination without changing the RTL.
- **Metastability protection:** the receiver passes the incoming `rx` line through a 2-stage synchronizer (`rx_sync_0`, `rx_sync_1`) before sampling it, since the serial line is asynchronous to the local clock.
- **Mid-bit sampling:** the receiver samples each bit at the midpoint of its bit period (not at the edge), which is standard UART practice to avoid sampling near a transition.

## Testbench Coverage

The testbench (`uart_tb.v`) runs 30 checks across four categories:

1. **Bit-pattern edge cases** — `0x00`, `0xFF`, `0x01`, `0x80`, `0xAA`, `0x55` — exercises every individual bit line plus alternating patterns.
2. **Back-to-back transmission** — sends 3 bytes with zero idle gap between them, verifying the receiver correctly re-synchronizes to each new start bit immediately after the previous stop bit.
3. **Randomized stress test** — 20 pseudo-random bytes (fixed seed for reproducibility).
4. **Robustness check** — asserts `tx_start` a second time while a transmission is already in progress (`tx_busy = 1`), verifying the design correctly ignores it and completes the original byte untouched.

## How to Run

Requires [Icarus Verilog](http://bleyer.org/icarus/) and [GTKWave](http://gtkwave.sourceforge.net/) (GTKWave is bundled with the Windows Icarus installer).

```bash
# Compile
iverilog -o uart_sim uart_tx.v uart_rx.v uart_tb.v

# Run simulation
vvp uart_sim

# View waveform
gtkwave uart_tb.vcd
```

Expected output:
```
TOTAL: 30 passed, 0 failed
ALL TESTS PASSED
```

## Waveform

See `waveform.png` for a simulation screenshot showing `tx_line`, `tx_busy`, `rx_data`, and `rx_done` across multiple transmitted bytes.

## Tech Stack

Verilog, Icarus Verilog (simulation), GTKWave (waveform viewing)