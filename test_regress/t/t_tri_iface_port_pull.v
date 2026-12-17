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

module weak_port (
    inout wire p,
    input logic en
);
  assign (weak0, weak1) p = en ? 1'b0 : 1'bz;
endmodule
interface port_pin (
    inout tri1 d
);
endinterface
module drv_child (
    port_pin i,
    input logic en
);
  weak_port u_port (
      i.d,
      en
  );
endmodule

// verilator lint_off MULTIDRIVEN
interface port_own_w (
    inout wire d
);
  logic oen = 1'b0;
  logic ov = 1'b0;
  assign d = oen ? ov : 1'bz;
endinterface
// verilator lint_on MULTIDRIVEN
module drv_own_w (
    port_own_w i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
endmodule

// verilator lint_off MULTIDRIVEN
interface port_wand (
    inout wand d
);
  logic oen = 1'b0;
  logic ov = 1'b0;
  assign d = oen ? ov : 1'bz;
endinterface
module drv_wand (
    port_wand i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
endmodule
interface port_sup0 (
    inout wire d
);
  logic oen = 1'b0;
  logic ov = 1'b0;
  assign (supply0, strong1) d = oen ? ov : 1'bz;
endinterface
// verilator lint_on MULTIDRIVEN
module drv_sup0 (
    port_sup0 i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
endmodule

// verilator lint_off MULTIDRIVEN
interface port_wbit (
    inout wire d
);
  logic oen = 1'b0;
  logic ov = 1'b0;
  assign d = oen ? ov : 1'bz;
endinterface
module drv_wbit (
    port_wbit i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
endmodule
interface port_sw1 (
    inout wire d
);
  logic oen = 1'b0;
  logic ov = 1'b0;
  assign (strong0, weak1) d = oen ? ov : 1'bz;
endinterface
// verilator lint_on MULTIDRIVEN
module drv_sw1 (
    port_sw1 i,
    input logic en
);
  assign i.d = en ? 1'b1 : 1'bz;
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

  // Test: a pulled port driven weakly through a reference by an instance's port, which the pull
  // beats
  logic chd_e = 1'b0;
  tri1 n_chd;
  port_pin p_chd (n_chd);
  drv_child u_chd (
      .i(p_chd),
      .en(chd_e)
  );
  initial begin
    #1;
    `checkh(n_chd, 1'b1);
    chd_e = 1'b1;
    #1;
    `checkh(n_chd, 1'b1);
  end

  // Test: a port connected to a wand net, driven 0 by its interface and 1 through a reference at
  // once, gives the wand of them
  logic ownw_e = 1'b0;
  // verilator lint_off MULTIDRIVEN
  wand n_ownw;
  // verilator lint_on MULTIDRIVEN
  port_own_w p_ownw (n_ownw);
  drv_own_w u_ownw (
      .i(p_ownw),
      .en(ownw_e)
  );
  initial begin
    p_ownw.oen = 1'b1;
    ownw_e = 1'b1;
    #1;
    `checkh(n_ownw, 1'b0);
  end

  // Test: a wand port driven 0 by its interface and 1 through a reference at once gives the wand
  // of them, and a port its interface drives 0 with supply strength beats a reference driving 1
  logic wnd_e = 1'b0;
  // verilator lint_off MULTIDRIVEN
  wire n_wnd;
  // verilator lint_on MULTIDRIVEN
  port_wand p_wnd (n_wnd);
  drv_wand u_wnd (
      .i(p_wnd),
      .en(wnd_e)
  );
  logic sp0_e = 1'b0;
  // verilator lint_off MULTIDRIVEN
  wire n_sp0;
  // verilator lint_on MULTIDRIVEN
  port_sup0 p_sp0 (n_sp0);
  drv_sup0 u_sp0 (
      .i(p_sp0),
      .en(sp0_e)
  );
  initial begin
    p_wnd.oen = 1'b1;
    wnd_e = 1'b1;
    p_sp0.oen = 1'b1;
    sp0_e = 1'b1;
    #1;
    `checkh(n_wnd, 1'b0);
    `checkh(n_sp0, 1'b0);
  end

  // Test: a port connected to a bit of a wand vector, driven 0 by its interface and 1 through
  // a reference at once, gives the wand of them
  logic wbit_e = 1'b0;
  // verilator lint_off MULTIDRIVEN
  wand [1:0] n_wbit;
  // verilator lint_on MULTIDRIVEN
  assign n_wbit[1] = 1'b1;
  port_wbit p_wbit (n_wbit[0]);
  drv_wbit u_wbit (
      .i(p_wbit),
      .en(wbit_e)
  );
  // Test: a port its interface drives 1 weakly, and a reference drives 1, on a net pulled to 0
  logic sw1_e = 1'b0;
  // verilator lint_off MULTIDRIVEN
  wire n_sw1;
  // verilator lint_on MULTIDRIVEN
  assign (pull0, pull1) n_sw1 = 1'b0;
  port_sw1 p_sw1 (n_sw1);
  drv_sw1 u_sw1 (
      .i(p_sw1),
      .en(sw1_e)
  );
  initial begin
    p_wbit.oen = 1'b1;
    wbit_e = 1'b1;
    p_sw1.oen = 1'b1;
    p_sw1.ov = 1'b1;
    sw1_e = 1'b1;
    #1;
    `checkh(n_wbit[0], 1'b0);
    `checkh(n_sw1, 1'b1);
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
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
