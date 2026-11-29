// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  localparam int END = 90;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] & crc[9];
  wire e = crc[21] | crc[25];

  // Attempts of an implication waiting in an until each fail (IEEE 1800-2023 16.12.12)
  int fail1 = 0, fail2 = 0, fail3 = 0;
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (e until b))
  else ++fail1;
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (e until_with b))
  else ++fail2;
  assert property (@(posedge clk) disable iff (cyc > END) a |-> (e s_until b))
  else ++fail3;

  bit ha[END + 1], hb[END + 1], he[END + 1];
  always @(posedge clk) begin
    if (cyc <= END) begin
      ha[cyc] = a;
      hb[cyc] = b;
      he[cyc] = e;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 4) begin
      automatic int e1 = 0, e2 = 0;
      for (int s = 0; s <= END; ++s) begin
        if (!ha[s]) continue;
        for (int k = s; k <= END; ++k) begin
          if (hb[k]) break;
          if (!he[k]) begin
            ++e1;
            break;
          end
        end
        for (int k = s; k <= END; ++k) begin
          if (!he[k]) begin
            ++e2;
            break;
          end
          if (hb[k]) break;
        end
      end
      `checkd(fail1, e1);
      `checkd(fail2, e2);
      `checkd(fail3, e1);
      `checkd(e1, 28);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
