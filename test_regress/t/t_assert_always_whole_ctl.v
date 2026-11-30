// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// The attempts of a whole property 'always p' start on every tick the assertion is on, and those
// in flight fail on the first tick where an evaluation of p started on or after their start
// fails, also while it is off, which stops only the start of attempts (IEEE 1800-2023 16.12.11,
// 20.11); an $assertkill ends them, then is an $assertoff. Checked per tick against a model of
// the attempts.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  bit on = 1;  // Whether the assertion is on, as the model sees it

  int fails = 0;
  int live = 0;  // Attempts in flight, of the model
  int exp_fails = 0, bad_ticks = 0, off_fails = 0;
  assert property (@(posedge clk) always a)
  else ++fails;
  // Of a sequence, the start ticks of the attempts in flight, of the model
  int seq_fails = 0, exp_seq_fails = 0, seq_off_fails = 0, tick = 0;
  int seq_starts[$];
  bit prev_a = 0;
  assert property (@(posedge clk) always (a ##1 b))
  else ++seq_fails;

  always @(posedge clk) begin
    if (on) ++live;
    if (!a) begin
      exp_fails += live;
      if (!on) off_fails += live;
      live = 0;
    end
    begin
      // The latest start of an evaluation failing on this tick
      int latest;
      latest = -1;
      if (prev_a && !b) latest = tick - 1;
      if (!a) latest = tick;
      if (on) seq_starts.push_back(tick);
      while (seq_starts.size() != 0 && seq_starts[0] <= latest) begin
        void'(seq_starts.pop_front());
        ++exp_seq_fails;
        if (!on) ++seq_off_fails;
      end
    end
    prev_a = a;
    ++tick;
  end
  always @(negedge clk) begin
    if (fails != exp_fails || seq_fails != exp_seq_fails) ++bad_ticks;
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
      seq_starts.delete();
      on = 0;
    end
    if (cyc == 99) begin
      `checkd(bad_ticks, 0);
      `checkd(exp_fails, 32);
      `checkd(off_fails, 9);
      `checkd(exp_seq_fails, 43);
      `checkd(seq_off_fails, 14);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
