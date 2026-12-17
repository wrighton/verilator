// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Synchronous drives giving z, through an inout port of an interface, also through a virtual
// interface, and to a net of the clocking block's own module

interface ifc (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_param (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_pair (
    input logic clk,
    inout wire [2:0] a,
    inout wire [3:0] b
);
  clocking cb @(posedge clk);
    output a, b;
  endclocking
endinterface

interface ifc_impure_val (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_logic (
    input logic clk,
    inout logic [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_cat (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

module var_port (
    input logic clk,
    output logic [3:0] o,
    output bit [3:0] ob
);
  clocking cb @(posedge clk);
    output o, ob;
  endclocking
  clocking cb2 @(negedge clk);
    output o;
  endclocking
  initial begin
    @(posedge clk);
    cb.o <= 4'h9;
    @(posedge clk);
    #1;
    `checkh(o, 4'h9);
    o = 4'h2;
    #1;
    `checkh(o, 4'h2);
    cb2.o <= 4'h8;
    @(negedge clk);
    #1;
    `checkh(o, 4'h8);
    if (o === 4'hf) cb.o <= 'z;
    cb.ob <= 4'bzz01;
    @(posedge clk);
    #1;
    `checkh(ob, 4'b0001);
  end
endmodule

interface ifc_mix (
    input logic clk,
    inout wire [2:0] a
);
  logic [3:0] m;
  clocking cb @(posedge clk);
    output a, m;
  endclocking
endinterface

interface ifc_cond (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_impure (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_vif (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

module var_clocked (
    input logic clk
);
  logic [6:0] q;
  clocking cb @(posedge clk);
    output q;
  endclocking
endmodule

class drv;
  virtual ifc vif;
  function new(virtual ifc v);
    vif = v;
  endfunction
  task drive(logic [6:0] v, logic off);
    @(posedge vif.clk);
    vif.cb.data <= off ? 'z : v;
  endtask
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  localparam logic [6:0] ZV = 'z;
  logic en = 1'b0;
  logic [6:0] v = 7'h00;
  int i = 0;
  logic off = 1'b0;
  wire [6:0] n;
  assign n = en ? 7'h4b : 'z;
  ifc u (
      .clk(clk),
      .data(n)
  );

  wire [6:0] np;
  assign np = en ? 7'h4b : 'z;
  ifc_param up (
      .clk(clk),
      .data(np)
  );

  wire [6:0] nv;
  assign nv = en ? 7'h4b : 'z;
  ifc uv (
      .clk(clk),
      .data(nv)
  );
  virtual ifc vif = uv;

  wire [6:0] nc;
  assign nc = en ? 7'h4b : 'z;
  ifc uc (
      .clk(clk),
      .data(nc)
  );
  drv d;

  wire [2:0] pa;
  wire [3:0] pb;
  ifc_pair upair (
      .clk(clk),
      .a(pa),
      .b(pb)
  );

  wire [2:0] pa2;
  wire [3:0] pb2;
  ifc_pair upair2 (
      .clk(clk),
      .a(pa2),
      .b(pb2)
  );
  virtual ifc_pair vpair = upair2;

  wire [6:0] nlg;
  ifc_logic ulg (
      .clk(clk),
      .data(nlg)
  );

  wire [6:0] nct;
  ifc_cat uct (
      .clk(clk),
      .data(nct)
  );

  // A variable and a 2-state port, which hold the last value written to them
  wire [3:0] nvp;
  wire [3:0] nbp;
  var_port uvp (
      .clk(clk),
      .o(nvp),
      .ob(nbp)
  );

  // An output a drive with a side effect in its value drives, as before
  wire [6:0] niv;
  ifc_impure_val uiv (
      .clk(clk),
      .data(niv)
  );
  int cond_calls = 0;
  function automatic bit cond_call();
    ++cond_calls;
    return 1'b0;
  endfunction

  wire [2:0] nmx;
  ifc_mix umx (
      .clk(clk),
      .a(nmx)
  );

  wire [6:0] ncd;
  ifc_cond ucd (
      .clk(clk),
      .data(ncd)
  );

  // An output a drive with a side effect in its target drives, as before
  wire [6:0] nim;
  ifc_impure uim (
      .clk(clk),
      .data(nim)
  );
  int calls = 0;
  function automatic int next_bit();
    ++calls;
    return 2;
  endfunction

  wire [6:0] nvo;
  assign nvo = en ? 7'h4b : 'z;
  ifc_vif uvo (
      .clk(clk),
      .data(nvo)
  );
  virtual ifc_vif vifo = uvo;

  // A variable, written also by the process, and an unpacked array, which keep their values
  logic [6:0] q;
  clocking cbq @(posedge clk);
    output q;
  endclocking
  logic [1:0] arr[2];
  clocking cba @(posedge clk);
    output arr;
  endclocking
  var_clocked uvar (clk);

  // verilator lint_off MULTIDRIVEN
  wire [6:0] nl;
  // verilator lint_on MULTIDRIVEN
  assign nl = en ? 7'h4b : 'z;
  clocking cbl @(posedge clk);
    output nl;
  endclocking

  initial begin
    d = new(uc);
    @(posedge clk);
    u.cb.data <= 7'h35;
    vif.cb.data <= 7'h35;
    cbl.nl <= 7'h35;
    @(posedge clk);
    #1;
    `checkh(n, 7'h35);
    `checkh(nv, 7'h35);
    `checkh(nl, 7'h35);
    // A constant
    u.cb.data <= 'z;
    vif.cb.data <= 'z;
    cbl.nl <= 'z;
    @(posedge clk);
    #1;
    `checkh(n, 7'bz);
    `checkh(nv, 7'bz);
    `checkh(nl, 7'bz);
    en = 1'b1;
    #1;
    `checkh(n, 7'h4b);
    `checkh(nv, 7'h4b);
    `checkh(nl, 7'h4b);
    en = 1'b0;
    // A value, then a parameter, the only z its clockvar is given
    up.cb.data <= 7'h21;
    @(posedge clk);
    #1;
    `checkh(np, 7'h21);
    up.cb.data <= ZV;
    @(posedge clk);
    #1;
    `checkh(np, 7'bz);
    // Some bits
    u.cb.data <= {3'bzzz, 4'h9};
    @(posedge clk);
    #1;
    `checkh(n, {3'bzzz, 4'h9});
    v = 7'h5a;
    u.cb.data <= {3'bzzz, v[3:0]};
    @(posedge clk);
    #1;
    `checkh(n, {3'bzzz, 4'ha});
    u.cb.data <= v;
    @(posedge clk);
    #1;
    `checkh(n, 7'h5a);
    u.cb.data[3:0] <= 4'bz;
    @(posedge clk);
    #1;
    `checkh(n, {3'b101, 4'bzzzz});
    // A condition
    v = 7'h52;
    u.cb.data <= en ? 'z : v;
    @(posedge clk);
    #1;
    `checkh(n, 7'h52);
    // After a cycle delay, with the condition and the index taken when the drive is made
    v = 7'h35;
    off = 1'b0;
    u.cb.data <= ##2 (off ? 'z : v);
    off = 1'b1;
    v = 7'h22;
    repeat (2) @(posedge clk);
    #1;
    `checkh(n, 7'h35);
    i = 0;
    u.cb.data[i] <= ##1 1'bz;
    i = 3;
    repeat (2) @(posedge clk);
    #1;
    `checkh(n, 7'b011010z);
    // To a concatenation of two
    {upair.cb.a, upair.cb.b} <= {3'bzzz, 4'h5};
    @(posedge clk);
    #1;
    `checkh(pa, 3'bz);
    `checkh(pb, 4'h5);
    {upair.cb.a, upair.cb.b} <= 7'h3c;
    @(posedge clk);
    #1;
    `checkh(pa, 3'h3);
    `checkh(pb, 4'hc);
    {upair.cb.a, upair.cb.b} <= {3'h2, 4'bzzzz};
    @(posedge clk);
    #1;
    `checkh(pa, 3'h2);
    `checkh(pb, 4'bz);
    {upair.cb.a, upair.cb.b} <= 7'h3c;
    @(posedge clk);
    #1;
    `checkh(pb, 4'hc);
    // Through a virtual interface, to a concatenation of two
    {vpair.cb.a, vpair.cb.b} <= {3'h1, 4'bzzzz};
    @(posedge clk);
    #1;
    `checkh(pa2, 3'h1);
    `checkh(pb2, 4'bz);
    // To an inout port of a data type
    ulg.cb.data <= 7'h4e;
    @(posedge clk);
    #1;
    `checkh(nlg, 7'h4e);
    ulg.cb.data <= 'z;
    @(posedge clk);
    #1;
    `checkh(nlg, 7'bz);
    // A concatenation of z and a variable, the only z the clockvar is given
    uct.cb.data <= {3'bzzz, v[3:0]};
    @(posedge clk);
    #1;
    `checkh(nct[6:4], 3'bz);
    `checkh(nct[3:0], v[3:0]);
    // verilator lint_off SIDEEFFECT
    uiv.cb.data <= cond_call() ? 'z : 7'h0f;
    // verilator lint_on SIDEEFFECT
    @(posedge clk);
    #1;
    `checkh(niv, 7'h0f);
    // To a concatenation of a port and a variable
    {umx.cb.a, umx.cb.m} <= {3'bzzz, 4'h5};
    @(posedge clk);
    #1;
    `checkh(nmx, 3'bz);
    `checkh(umx.m, 4'h5);
    {umx.cb.a, umx.cb.m} <= 7'h3c;
    @(posedge clk);
    #1;
    `checkh(nmx, 3'h3);
    `checkh(umx.m, 4'hc);
    // A condition, the only z the clockvar is given
    off = 1'b0;
    ucd.cb.data <= off ? 'z : 7'h19;
    @(posedge clk);
    #1;
    `checkh(ncd, 7'h19);
    off = 1'b1;
    ucd.cb.data <= off ? 'z : 7'h19;
    @(posedge clk);
    #1;
    `checkh(ncd, 7'bz);
    uim.cb.data <= 7'h00;
    @(posedge clk);
    // verilator lint_off SIDEEFFECT
    uim.cb.data[next_bit()] <= 1'bz;
    // verilator lint_on SIDEEFFECT
    @(posedge clk);
    #1;
    `checkh(nim[6:3], 4'h0);
    `checkh(nim[1:0], 2'h0);
    // Only through a virtual interface
    vifo.cb.data <= 7'h2d;
    @(posedge clk);
    #1;
    `checkh(nvo, 7'h2d);
    vifo.cb.data <= 'z;
    @(posedge clk);
    #1;
    `checkh(nvo, 7'bz);
    // To a variable, the last value written to it
    cbq.q <= 7'h35;
    @(posedge clk);
    #1;
    `checkh(q, 7'h35);
    q = 7'h11;
    #1;
    `checkh(q, 7'h11);
    if (q === 7'h00) cbq.q <= 'z;
    cba.arr <= '{2'b01, 2'b10};
    uvar.cb.q <= 7'h5a;
    @(posedge clk);
    #1;
    `checkh(arr[0], 2'b01);
    if (q === 7'h00) cba.arr <= '{2'bzz, 2'b10};
    `checkh(uvar.q, 7'h5a);
    // Through a virtual interface in a class
    d.drive(7'h1c, 1'b0);
    @(posedge clk);
    #1;
    `checkh(nc, 7'h1c);
    d.drive(7'h1c, 1'b1);
    @(posedge clk);
    #1;
    `checkh(nc, 7'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
