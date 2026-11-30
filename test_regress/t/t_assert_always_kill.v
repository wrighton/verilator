// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An $assertkill ends the attempts in flight of a whole property 'always p' (IEEE 1800-2023
// 20.11), so they no longer fail, and attempts start while the assertion is on: on the tick
// after a kill between ticks if an on follows the kill, of p a boolean or a sequence. Each
// check is the number of attempts failing on a tick: ka and kb make the attempts from ticks
// 28 and 29 fail on tick 30 but for the kill, and a and b of a CRC fail now and then.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  // Mostly true, so the attempts live long
  wire a = crc[0] | crc[3] | crc[7];
  wire b = crc[5] | crc[9] | crc[11];
  wire ka = cyc == 28 || cyc == 29 || cyc >= 33;
  wire kb = !(cyc == 31 || cyc == 32);
  localparam int END = 100;
  int kfails[4][END + 8];

  k_seq :
  assert property (@(posedge clk) disable iff (cyc > END) always (ka ##3 kb))
  else ++kfails[0][$sampled(cyc)];
  k_bool :
  assert property (@(posedge clk) disable iff (cyc > END) always ka)
  else ++kfails[1][$sampled(cyc)];
  k_crc :
  assert property (@(posedge clk) disable iff (cyc > END) always (a ##2 b))
  else ++kfails[2][$sampled(cyc)];
  k_crc_bool :
  assert property (@(posedge clk) disable iff (cyc > END) always a)
  else ++kfails[3][$sampled(cyc)];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 5) begin
      // The failures by tick around the kills, and in all
      for (int t = 26; t <= 66; ++t) begin
        automatic int expFails[4] = '{default: 0};
        if (t == 26) expFails[0] = 1;
        if (t == 27) expFails[0] = 1;
        // The attempt started on tick 30, after the kill and the on, as ka does not hold
        if (t == 30) expFails[0] = 1;
        if (t == 31) expFails[0] = 1;
        if (t == 32) expFails[0] = 1;
        if (t == 26) expFails[1] = 1;
        if (t == 27) expFails[1] = 1;
        if (t == 30) expFails[1] = 1;
        if (t == 31) expFails[1] = 1;
        if (t == 32) expFails[1] = 1;
        if (t == 26) expFails[2] = 1;
        if (t == 29) expFails[2] = 3;
        if (t == 32) expFails[2] = 3;
        if (t == 48) expFails[2] = 14;
        if (t == 63) expFails[2] = 3;
        if (t == 26) expFails[3] = 1;
        if (t == 29) expFails[3] = 3;
        if (t == 32) expFails[3] = 3;
        if (t == 63) expFails[3] = 3;
        for (int k = 0; k < 4; ++k) `checkd(kfails[k][t], expFails[k]);
      end
      for (int k = 0; k < 4; ++k) begin
        automatic int total = 0;
        foreach (kfails[k][t]) total += kfails[k][t];
        `checkd(total, k == 0 ? 31 : k == 1 ? 31 : k == 2 ? 86 : 72);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  // Between the ticks: a kill and an on before tick 30, and a kill before tick 60 with an on
  // before tick 61
  always @(negedge clk) begin
    if (cyc == 30) begin
      $assertkill;
      $asserton;
    end
    if (cyc == 60) $assertkill;
    if (cyc == 61) $asserton;
  end
endmodule
