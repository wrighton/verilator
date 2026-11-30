// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[1];
  wire c = crc[2];
  wire [3:0] e = {crc[3] & crc[7], crc[4] & crc[8], crc[5] & crc[9], crc[6] & crc[10]};

  int pass[8];
  int fail[8];

  // Nests of the four kinds, the outermost level holding deciding (IEEE 1800-2023 16.12.14)
  assert property (@(posedge clk) disable iff (cyc < 2)
      sync_reject_on (e[0]) (sync_accept_on (e[1]) (reject_on (e[2]) (accept_on (e[3]) (c |=> b)))))
    ++pass[0];
  else ++fail[0];
  assert property (@(posedge clk) disable iff (cyc < 2)
      sync_accept_on (e[0]) (sync_accept_on (e[1]) (sync_accept_on (e[2]) (b ##1 c))))
    ++pass[1];
  else ++fail[1];
  // An abort in an operand of an abort's body, not its whole body
  assert property (@(posedge clk) disable iff (cyc < 2)
      reject_on (e[1]) ((accept_on (e[0]) (c |=> b)) and (b |-> ##1 c)))
    ++pass[2];
  else ++fail[2];
  assert property (@(posedge clk) disable iff (cyc < 2)
      a or (sync_reject_on (e[3]) (reject_on (e[2]) (c |=> b))))
    ++pass[3];
  else ++fail[3];
  assert property (@(posedge clk) disable iff (cyc < 2)
      accept_on (e[2]) (reject_on (e[3]) (b [*2] ##1 c)))
    ++pass[4];
  else ++fail[4];
  assert property (@(posedge clk) disable iff (cyc < 2)
      sync_reject_on (e[1]) (sync_accept_on (e[3]) (c |-> ##2 b)))
    ++pass[5];
  else ++fail[5];

  // A level with the condition of a level enclosing it never fires, as the outer one does first
  assert property (@(posedge clk) disable iff (cyc < 2)
      reject_on (e[0]) (sync_accept_on (e[1]) (sync_reject_on (e[0]) (a [*2] ##1 b))))
    ++pass[6];
  else ++fail[6];
  assert property (@(posedge clk) disable iff (cyc < 2)
      reject_on (e[0]) (sync_accept_on (e[1]) (a [*2] ##1 b)))
    ++pass[7];
  else ++fail[7];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 200) begin
      `checkd(pass[0], 108);
      `checkd(fail[0], 90);
      `checkd(pass[1], 153);
      `checkd(fail[1], 45);
      `checkd(pass[2], 103);
      `checkd(fail[2], 95);
      `checkd(pass[3], 127);
      `checkd(fail[3], 71);
      `checkd(pass[4], 60);
      `checkd(fail[4], 138);
      `checkd(pass[5], 130);
      `checkd(fail[5], 68);
      `checkd(pass[6], pass[7]);
      `checkd(fail[6], fail[7]);
      `checkd(pass[7], 72);
      `checkd(fail[7], 126);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
