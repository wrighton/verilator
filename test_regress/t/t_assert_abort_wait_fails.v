// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort of an assertion over a sequence ending in a wait without a bound fails each attempt in
// flight on a tick its condition holds, from the start of the attempt to its first match, which
// decides it (IEEE 1800-2023 16.12.14, 16.14.1); an attempt that passed is not failed again.
// The assertions have a fail action only. The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 250;
  localparam int N = 4;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  wire c = crc[8] | crc[23];
  wire f = crc[16] & crc[37];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int fails[N];
  assert property (@(posedge clk) disable iff (cyc > END) reject_on (f) (a ##[1:$] c))
  else ++fails[0];
  assert property (@(posedge clk) disable iff (cyc > END) reject_on (f) (a ##1 b ##[1:$] c))
  else ++fails[1];
  assert property (@(posedge clk) disable iff (cyc > END) sync_reject_on (f) (a ##[2:$] b))
  else ++fails[2];
  assert property (@(posedge clk) disable iff (cyc > END) reject_on (f) (a ##1 b [-> 2]))
  else ++fails[3];

  // Sampled values of each tick
  bit ah[END + 8], bh[END + 8], ch[END + 8], fh[END + 8];
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      fh[cyc] = f;
    end
  end

  // Whether the attempt of property p started on tick s fails by END
  function automatic bit failsBy(int p, int s);
    int count = 0;
    for (int t = s; t <= END; ++t) begin
      if (fh[t]) return 1;
      if (t == s) begin
        if (!ah[t]) return 1;
        continue;
      end
      case (p)
        0: if (ch[t]) return 0;
        1: begin
          if (t == s + 1) begin
            if (!bh[t]) return 1;
          end
          else if (ch[t]) return 0;
        end
        2: if (t >= s + 2 && bh[t]) return 0;
        default: begin
          count += int'(bh[t]);
          if (count == 2) return 0;
        end
      endcase
    end
    return 0;
  endfunction

  function automatic int expFails(int p);
    int count = 0;
    for (int s = 0; s <= END; ++s) count += int'(failsBy(p, s));
    return count;
  endfunction

  always @(negedge clk) begin
    if (cyc == END + 6) begin
      for (int p = 0; p < N; ++p) `checkd(fails[p], expFails(p));
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
