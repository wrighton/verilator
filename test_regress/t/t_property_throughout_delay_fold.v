// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A throughout after a fixed cycle delay holds on the same ticks as its sequence with the guard
// conjoined into each tick (IEEE 1800-2023 16.9.9), so an attempt passes or fails once
// (16.14.1). The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 250;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17] | crc[29];
  wire c = crc[8] | crc[23];
  wire d = crc[12] | crc[30];
  wire e = crc[16] | crc[37];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  localparam int N = 4;
  int passes[N], fails[N];
  assert property (@(posedge clk) disable iff (cyc > END) a ##2 (b throughout c)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) d |-> ##2 (b throughout c [* 1:2]))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) d |-> ##1 (b throughout (c ##1 e)))
    ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) d |=> ##2 (b throughout (c ##2 e)))
    ++passes[3];
  else ++fails[3];

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], dh[END + 8], eh[END + 8];
  always @(posedge clk) begin
    if (cyc <= END + 6) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
      eh[cyc] = e;
    end
  end

  // Outcome of the attempt of property p started on tick s: 1 passing, 0 failing, 2 passing
  // vacuously; t is the tick it is decided on
  function automatic int outcome(int p, int s, output int t);
    t = s;
    case (p)
      0: begin
        if (!ah[s]) return 0;
        t = s + 2;
        return int'(bh[t] && ch[t]);
      end
      1: begin
        // c [* 1:2] matches first on its first tick
        if (!dh[s]) return 2;
        t = s + 2;
        return int'(bh[t] && ch[t]);
      end
      2: begin
        if (!dh[s]) return 2;
        t = s + 1;
        if (!(bh[t] && ch[t])) return 0;
        t = s + 2;
        return int'(bh[t] && eh[t]);
      end
      default: begin
        if (!dh[s]) return 2;
        t = s + 3;
        if (!(bh[t] && ch[t])) return 0;
        t = s + 4;
        if (!bh[t]) return 0;
        t = s + 5;
        return int'(bh[t] && eh[t]);
      end
    endcase
  endfunction

  function automatic int expCount(int p, bit pass);
    int count = 0;
    int t;
    for (int s = 0; s <= END; ++s) begin
      const int o = outcome(p, s, t);
      if (t <= END && (pass ? o != 0 : o == 0)) ++count;
    end
    return count;
  endfunction

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, 1));
        `checkd(fails[p], expCount(p, 0));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
