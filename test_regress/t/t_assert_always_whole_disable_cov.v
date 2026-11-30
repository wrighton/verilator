// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A procedural assertion of a whole property 'always a' starts an attempt on each tick its
// procedure reaches it, and those in flight fail on the first tick where a fails, also one it
// does not reach (IEEE 1800-2023 16.14.6, 16.12.11), unless disabled: an attempt is disabled
// where its disable condition holds at any time from its start to its end (16.12), so rst,
// which changes only between ticks, disables the attempts in flight, and those starting on a
// tick where it holds. Checked per tick against a model of the attempts.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire en = crc[7] | crc[11];
  bit rst = 0;

  int fails = 0;
  always @(posedge clk) begin
    if (en) assert property (disable iff (rst) always a) else ++fails;
  end

  // Of the model, reading the values sampled on the tick
  int live = 0;  // Attempts in flight
  int exp_fails = 0;
  int disabled = 0;  // Ticks rst disabled attempts in flight
  always @(posedge clk) begin
    if (rst) begin
      disabled += int'(live != 0);
      live = 0;
    end else begin
      if (en) ++live;
      if (!a) begin
        exp_fails += live;
        live = 0;
      end
    end
  end

  int bad_ticks = 0;
  always @(negedge clk) begin
    if (fails != exp_fails) ++bad_ticks;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    rst <= crc[20] & crc[21];
    if (cyc == 99) begin
      `checkd(bad_ticks, 0);
      if (disabled == 0 || exp_fails == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
