// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An inout port of an interface driven through interface references drives its connection with
// those drivers, also where the port or the net it connects to is pulled

interface port_tri1 (
    inout tri1 d
);
endinterface
interface port_wire (
    inout wire d
);
endinterface
interface port_vec (
    inout wire [3:0] d
);
endinterface
interface port_own (
    inout wire [1:0] d
);
  logic en = 1'b0;
  assign d[1] = en ? 1'b1 : 1'bz;
endinterface

interface port_own1 (
    inout tri1 d
);
  logic en = 1'b0;
  assign d = en ? 1'b0 : 1'bz;
endinterface
module drv_own1 (
    port_own1 i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
endmodule

interface port_supply (
    inout tri1 d
);
  assign (supply0, supply1) d = 1'b1;
endinterface
module drv_supply (
    port_supply i,
    input logic en
);
  assign i.d = en ? 1'b0 : 1'bz;
endmodule

module drv_two_a (
    port_tri1 i,
    input logic en
);
  assign i.d = en ? 1'b0 : 1'bz;
endmodule
module drv_two_b (
    port_tri1 i,
    input logic en
);
  assign i.d = en ? 1'b0 : 1'bz;
endmodule

module drv_tri1 (
    port_tri1 i,
    input logic en
);
  assign i.d = en ? 1'b0 : 1'bz;
endmodule
module drv_wire (
    port_wire i,
    input logic en
);
  assign i.d = en ? 1'b0 : 1'bz;
endmodule
module drv_vec (
    port_vec i,
    input logic en
);
  assign i.d[1:0] = en ? 2'b10 : 2'bzz;
endmodule
module drv_own (
    port_own i,
    input logic en
);
  assign i.d[0] = en ? 1'b0 : 1'bz;
endmodule

module t;
  logic en = 1'b0;

  // Test: a pulled port connected to a pulled net and to a net
  tri1 n_tri1;
  port_tri1 p_tri1 (n_tri1);
  drv_tri1 u_tri1 (
      .i(p_tri1),
      .en(en)
  );
  wire n_tri1w;
  port_tri1 p_tri1w (n_tri1w);
  drv_tri1 u_tri1w (
      .i(p_tri1w),
      .en(en)
  );
  // Test: a port connected to a net pulled with default, weak and pull strength
  wire n_pu;
  pullup (n_pu);
  port_wire p_pu (n_pu);
  drv_wire u_pu (
      .i(p_pu),
      .en(en)
  );
  wire n_weak;
  pullup (weak1) (n_weak);
  port_wire p_weak (n_weak);
  drv_wire u_weak (
      .i(p_weak),
      .en(en)
  );
  wire n_pull;
  pullup (pull1) (n_pull);
  port_wire p_pull (n_pull);
  drv_wire u_pull (
      .i(p_pull),
      .en(en)
  );
  // Test: some bits of a port driven, the others pulled on its connection
  wire [3:0] n_vec;
  pullup (n_vec[3]);
  pullup (n_vec[2]);
  port_vec p_vec (n_vec);
  drv_vec u_vec (
      .i(p_vec),
      .en(en)
  );
  // Test: a port driven also in its interface
  wire [1:0] n_own;
  port_own p_own (n_own);
  drv_own u_own (
      .i(p_own),
      .en(en)
  );

  // Test: a pulled port driven in its interface, the drivers through references off
  wire n_own1;
  port_own1 p_own1 (n_own1);
  drv_own1 u_own1 (
      .i(p_own1),
      .en(1'b0)
  );

  // Test: a port driven with supply strength in its interface, which a reference does not beat
  logic sup_e = 1'b0;
  tri1 n_sup;
  port_supply p_sup (n_sup);
  drv_supply u_sup (
      .i(p_sup),
      .en(sup_e)
  );
  initial begin
    #1;
    `checkh(n_sup, 1'b1);
    sup_e = 1'b1;
    #1;
    `checkh(n_sup, 1'b1);
  end

  // Test: a pulled port driven through references of two modules, one at a time
  logic two_a = 1'b0;
  logic two_b = 1'b0;
  tri1 n_two;
  port_tri1 p_two (n_two);
  drv_two_a u_two_a (
      .i(p_two),
      .en(two_a)
  );
  drv_two_b u_two_b (
      .i(p_two),
      .en(two_b)
  );
  initial begin
    #1;
    `checkh(n_two, 1'b1);
    two_b = 1'b1;
    #1;
    `checkh(n_two, 1'b0);
    two_b = 1'b0;
    two_a = 1'b1;
    #1;
    `checkh(n_two, 1'b0);
    two_a = 1'b0;
    #1;
    `checkh(n_two, 1'b1);
  end

  initial begin
    #1;
    `checkh(n_own1, 1'b1);
    `checkh(n_tri1, 1'b1);
    `checkh(n_tri1w, 1'b1);
    `checkh(n_pu, 1'b1);
    `checkh(n_weak, 1'b1);
    `checkh(n_pull, 1'b1);
    `checkh(n_vec, 4'b11zz);
    `checkh(n_own, 2'bzz);
    `checkh(p_vec.d[3:2], 2'b11);
    `checkh(p_vec.d[1:0], 2'bzz);
    en = 1'b1;
    p_own.en = 1'b1;
    p_own1.en = 1'b1;
    #1;
    `checkh(n_own1, 1'b0);
    `checkh(n_tri1, 1'b0);
    `checkh(n_tri1w, 1'b0);
    `checkh(n_pu, 1'b0);
    `checkh(n_weak, 1'b0);
    `checkh(n_pull, 1'b0);
    `checkh(n_vec, 4'b1110);
    `checkh(n_own, 2'b10);
    `checkh(p_tri1.d, 1'b0);
    `checkh(p_vec.d, 4'b1110);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
