// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A procedural assertion of a whole property 'always a' starts an attempt on each tick its
// procedure reaches it, and those in flight fail on the first tick where a fails, also one it
// does not reach (IEEE 1800-2023 16.14.6, 16.12.11). Checked per tick against a model of the
// attempts.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire en = crc[7] | crc[11];

  int fails[2];
  int live[2];  // Attempts in flight, of the model
  int exp_fails[2];
  int bad_ticks = 0;
  always @(posedge clk) begin
    if (en) assert property (always a) else ++fails[0];
    assert property (always a)
    else ++fails[1];
  end

  always @(posedge clk) begin
    if (en) ++live[0];
    ++live[1];
    if (!a) begin
      for (int i = 0; i < 2; ++i) begin
        exp_fails[i] += live[i];
        live[i] = 0;
      end
    end
  end
  always @(negedge clk) begin
    if (fails[0] != exp_fails[0] || fails[1] != exp_fails[1]) ++bad_ticks;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      `checkd(bad_ticks, 0);
      `checkd(exp_fails[0], 74);
      `checkd(exp_fails[1], 100);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
