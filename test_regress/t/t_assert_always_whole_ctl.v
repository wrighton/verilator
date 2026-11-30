// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The attempts of a whole property 'always a' start on every tick the assertion is on, and those
// in flight fail on the first tick where a fails, also while it is off, which stops only the
// start of attempts (IEEE 1800-2023 20.11); an $assertkill ends them, then is an $assertoff.
// Checked per tick against a model of the attempts.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  bit on = 1;  // Whether the assertion is on, as the model sees it

  int fails = 0;
  int live = 0;  // Attempts in flight, of the model
  int exp_fails = 0, bad_ticks = 0, off_fails = 0;
  assert property (@(posedge clk) always a)
  else ++fails;

  always @(posedge clk) begin
    if (on) ++live;
    if (!a) begin
      exp_fails += live;
      if (!on) off_fails += live;
      live = 0;
    end
  end
  always @(negedge clk) begin
    if (fails != exp_fails) ++bad_ticks;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc % 20 == 3) begin
      $assertoff;
      on = 0;
    end
    if (cyc % 20 == 9) begin
      $asserton;
      on = 1;
    end
    if (cyc % 40 == 15) begin
      // Also an $assertoff
      $assertkill;
      live = 0;
      on = 0;
    end
    if (cyc == 99) begin
      `checkd(bad_ticks, 0);
      `checkd(exp_fails, 32);
      `checkd(off_fails, 9);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
