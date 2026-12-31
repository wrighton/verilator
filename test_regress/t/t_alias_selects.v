// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%b exp='b%b\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Ports declared without a net type are nets (IEEE 1800-2023 23.2.2.3)
module Join (
    inout [3:0] p,
    inout [3:0] q
);
  alias p = q;
endmodule

module t;
  logic [3:0] v = 4'b0001;

  // A net's delay also applies when an alias reorders its bits, and to a driver of some bits
  wire [3:0] #3 b;
  wire [3:0] a;
  alias b = {a[0], a[1], a[2], a[3]};
  assign a = v;
  wire [3:0] #3 part;
  assign part[0] = v[0];
  assign part[3:1] = v[3:1];

  // A port left open is a net of its own
  wire [3:0] open;
  Join join_open (
      .p(),
      .q(open)
  );
  assign open = 4'b0101;

  // Elements of a packed array
  wire logic [1:0][2:0] n0;
  wire [3:0] n1;
  wire n2;
  alias {n0[0][0:0], n1, n2} = n0;
  wire logic [1:0][2:0] m0;
  wire [5:0] m1;
  alias {m0[1], m0[0]} = m1;
  assign m1 = 6'b010_110;

  initial begin
    #1;
    `checkb(open, 4'b0101);
    `checkb(m0[1], 3'b010);
    `checkb(m0[0][1:0], 2'b10);
    #1;
    #1;
    `checkb(m1, 6'b010_110);
    #2;
    v = 4'b0010;
    #1;
    `checkb(a, 4'b0001);
    `checkb(b, 4'b1000);
    `checkb(part, 4'b0001);
    #3;
    `checkb(a, 4'b0010);
    `checkb(b, 4'b0100);
    `checkb(part, 4'b0010);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
