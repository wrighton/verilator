// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire [11:0] din = crc[11:0];
  logic [11:0] dout;
  wire [3:0] dhi = crc[15:12];
  logic [3:0] ohi;
  logic [11:0] olo;
  byte unsigned dq[$];
  byte unsigned rq[$];
  byte unsigned rq2[$];
  byte unsigned exp2[$];

  // Streams connected to queue ports: the input is zero-filled to whole bytes, the output takes
  // the leftmost bits
  sub u_sub (
      .iq({>>byte{din}}),
      .oq({>>{dout}})
  );
  // Streams of several packed operands
  sub u_cat (
      .iq({<<8{dhi, din}}),
      .oq({>>{ohi, olo}})
  );
  // Streams of one dynamically sized operand, a '<<' one into the input
  sub u_dyn (
      .iq({<<8{dq}}),
      .oq({<<8{rq}})
  );
  sub u_dyn2 (
      .iq({<<{dq}}),
      .oq({>>{rq2}})
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    `checkh(dout, din);
    `checkh({ohi, olo}, {din[7:0], dhi, din[11:8]});
    dq <= {crc[7:0], crc[15:8], crc[23:16]};
    if (cyc > 0) begin
      `checkh(rq.size(), 3);
      `checkh({rq[0], rq[1], rq[2]}, {dq[0], dq[1], dq[2]});
      exp2 = {<<{dq}};
      `checkh(rq2.size(), 3);
      `checkh({rq2[0], rq2[1], rq2[2]}, {exp2[0], exp2[1], exp2[2]});
    end
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule

module sub (
    input byte unsigned iq[$],
    output byte unsigned oq[$]
);
  assign oq = iq;
endmodule
