// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2025 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

interface my_if #(
    parameter WIDTH = 1
);
  logic [WIDTH-1:0] sig_a, sig_b, sig_c, sig_d;
  logic [WIDTH-1:0] sig_e, sig_f;
  // Multiple expressions same direction
  logic [WIDTH-1:0] m1, m2, m3;
  logic [WIDTH-1:0] sig_g, sig_h;

  modport mp1(input .a(sig_a), output .b(sig_b));
  modport mp2(input .a(sig_c), output .b(sig_d));
  // Mixed regular and expression items
  modport mp3(input sig_e, output .f(sig_f));
  // Multiple expressions with same direction
  modport mp4(input .in1(m1), input .in2(m2), output .out(m3));
  // Expression port names hiding interface items of the same name
  modport mp_hide(input .sig_a(sig_g), output .sig_b(sig_h));
endinterface

module mod_hide (
    my_if.mp_hide i
);
  assign i.sig_b = i.sig_a;
endmodule

module mod1 (
    my_if.mp1 i
);
  assign i.b = i.a;
endmodule

module mod2 (
    my_if.mp2 i
);
  assign i.b = i.a;
endmodule

module mod3 (
    my_if.mp3 i
);
  assign i.f = i.sig_e;  // sig_e is regular, f is expression
endmodule

module mod4 (
    my_if.mp4 i
);
  assign i.out = i.in1 ^ i.in2;
endmodule

// Multiple instances of the interface, including interface array elements
interface my_if5;
  logic [6:0] d;
  logic [6:0] q;
  modport mp(input .ali(d), output .alo(q));
endinterface

module mod5 (
    my_if5.mp i
);
  assign i.alo = i.ali + 7'h1;
endmodule

// Ports named as the other's variable
interface my_if6;
  logic [6:0] x;
  logic [6:0] y;
  modport mp(input.x(y), input.y(x));
endinterface

// Ports named as the other's variable, written through
interface my_if6w;
  logic [6:0] x;
  logic [6:0] y;
  modport mp(output.x(y), output.y(x));
endinterface

module mod6w (
    my_if6w.mp i,
    input logic [6:0] vx,
    input logic [6:0] vy
);
  assign i.x = vx;
  assign i.y = vy;
endmodule

// Ports named as the other's variable, by reference
interface my_if6r;
  int a;
  int b;
  modport mp(ref.a(b), ref.b(a));
endinterface

module mod6r (
    my_if6r.mp i
);
  initial begin
    for (int n = 1; n < 4; ++n) begin
      i.a = n * 3;
      i.b = n * 5;
      #2;
    end
  end
endmodule

// Tasks and functions imported through such a modport, naming the interface's items
interface my_if6f;
  int a;
  int b;
  task automatic write_b(int v);
    b = v;
  endtask
  function automatic int read_a();
    return a;
  endfunction
  modport mp(input.a(b), input.b(a), import write_b, import read_a);
endinterface

module mod6f (
    my_if6f.mp i,
    input int v,
    output int o
);
  always_comb i.write_b(v);
  assign o = i.read_a();
endmodule

// An expression naming an item through the interface's own name
interface my_if9;
  logic [6:0] x;
  modport mp(input.q(my_if9.x));
endinterface

module mod9 (
    my_if9.mp i,
    output logic [6:0] oq
);
  assign oq = i.q;
endmodule

// Writes of a member of an object through an input port of its handle, also of a handle in an
// array, queue or struct, or of a type given by a type reference
class obj10;
  logic [6:0] data;
  logic [6:0] tdata;
  obj10 next;
endclass

typedef struct {obj10 c;} hold10_t;
typedef obj10 objq10_t[$];

interface my_if10;
  obj10 o;
  obj10 fa[2];
  obj10 ra[3:1];
  obj10 da[];
  obj10 qa[$];
  obj10 aa[int];
  obj10 wa[*];
  hold10_t sa[byte];
  objq10_t ta;
  typedef type (o) objt10_t;
  objt10_t tt;
  modport mp(
      input.h(o),
      input.hf(fa),
      input.hr(ra),
      input.hd(da),
      input.hq(qa),
      input.ha(aa),
      input.hw(wa),
      input.hs(sa),
      input.ht(ta),
      input.htt(tt)
  );
endinterface

module mod10 (
    my_if10.mp i,
    input logic [6:0] v
);
  task automatic set(output logic [6:0] t, input logic [6:0] x);
    t = x;
  endtask
  always @(v) begin
    i.h.data <= v;
    set(i.h.tdata, v + 7'h1);
    i.h.next.data = v + 7'h2;
    i.hf[1].data = v + 7'h3;
    i.hr[3].data = v + 7'h4;
    i.hd[0].data = v + 7'h5;
    i.hq[0].data = v + 7'h6;
    i.ha[-5].data <= v + 7'h7;
    i.hw[3].data = v + 7'h8;
    i.hs[7].c.data = v + 7'h9;
    set(i.ht[1].tdata, v + 7'ha);
    i.htt.data = v + 7'hb;
  end
endmodule

// A port of the interface's item, then one naming the item in an expression
interface my_if8;
  logic [6:0] b;
  modport mp(input b, input.a(b));
endinterface

module mod8 (
    my_if8.mp i,
    output logic [6:0] oa,
    output logic [6:0] ob
);
  assign oa = i.a;
  assign ob = i.b;
endmodule

// A port named like a nested interface another port's expression names
interface my_if7_inner;
  logic [6:0] s;
endinterface
interface my_if7;
  my_if7_inner inner ();
  logic [6:0] z;
  modport mp(input.inner(z), input.q(inner.s));
endinterface

module mod7 (
    my_if7.mp i,
    output logic [6:0] oq
);
  assign oq = i.q;
endmodule

module mod6 (
    my_if6.mp i,
    output logic [6:0] ox,
    output logic [6:0] oy
);
  assign ox = i.x;
  assign oy = i.y;
endmodule

module top ();
  my_if #(.WIDTH(8)) myIf ();

  mod_hide mod_hidei (myIf.mp_hide);
  assign myIf.sig_g = 8'h5A;
  initial begin
    #1;
    `checkh(myIf.sig_h, 8'h5A);
  end

  assign myIf.sig_a = 8'h42, myIf.sig_c = 8'hAB;
  assign myIf.sig_e = 8'hCD;
  assign myIf.m1 = 8'hF0, myIf.m2 = 8'h0F;

  mod1 mod1i (myIf.mp1);
  mod2 mod2i (myIf.mp2);
  mod3 mod3i (myIf.mp3);
  mod4 mod4i (myIf.mp4);

  my_if6 if6 ();
  logic [6:0] o6x, o6y;
  assign if6.x = 7'h11, if6.y = 7'h22;
  mod6 mod6i (
      .i(if6),
      .ox(o6x),
      .oy(o6y)
  );
  initial begin
    #1;
    `checkh(o6x, 7'h22);
    `checkh(o6y, 7'h11);
  end

  my_if6w if6w ();
  logic [6:0] v6x = 7'h0, v6y = 7'h0;
  mod6w mod6wi (
      .i(if6w),
      .vx(v6x),
      .vy(v6y)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      v6x = 7'(n * 3);
      v6y = 7'(n * 5);
      #1;
      `checkh(if6w.y, 7'(n * 3));
      `checkh(if6w.x, 7'(n * 5));
    end
  end

  my_if6r if6r ();
  mod6r mod6ri (.i(if6r));
  initial begin
    #1;
    for (int n = 1; n < 4; ++n) begin
      `checkh(if6r.b, n * 3);
      `checkh(if6r.a, n * 5);
      #2;
    end
  end

  my_if6f if6f ();
  int v6f = 0, o6f;
  mod6f mod6fi (
      .i(if6f),
      .v(v6f),
      .o(o6f)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      if6f.a = n * 7;
      v6f = n * 11;
      #1;
      `checkh(if6f.b, n * 11);
      `checkh(o6f, n * 7);
    end
  end

  my_if9 if9a ();
  my_if9 if9b ();
  logic [6:0] o9a, o9b;
  assign if9a.x = 7'h19;
  assign if9b.x = 7'h29;
  mod9 mod9ai (
      .i(if9a),
      .oq(o9a)
  );
  mod9 mod9bi (
      .i(if9b),
      .oq(o9b)
  );
  initial begin
    #1;
    `checkh(o9a, 7'h19);
    `checkh(o9b, 7'h29);
  end

  my_if10 if10 ();
  logic [6:0] v10;
  mod10 mod10i (
      .i(if10),
      .v(v10)
  );
  initial begin
    obj10 q0;
    obj10 t1;
    q0 = new;
    t1 = new;
    if10.o = new;
    if10.o.next = new;
    if10.fa[1] = new;
    if10.ra[3] = new;
    if10.da = new[1];
    if10.da[0] = new;
    if10.qa.push_back(q0);
    if10.aa[-5] = new;
    if10.wa[3] = new;
    if10.sa[7].c = new;
    if10.ta.push_back(null);
    if10.ta.push_back(t1);
    if10.tt = new;
    for (int n = 1; n < 4; ++n) begin
      v10 = 7'(n * 13);
      #1;
      `checkh(if10.o.data, 7'(n * 13));
      `checkh(if10.o.tdata, 7'(n * 13 + 1));
      `checkh(if10.o.next.data, 7'(n * 13 + 2));
      `checkh(if10.fa[1].data, 7'(n * 13 + 3));
      `checkh(if10.ra[3].data, 7'(n * 13 + 4));
      `checkh(if10.da[0].data, 7'(n * 13 + 5));
      `checkh(q0.data, 7'(n * 13 + 6));
      `checkh(if10.aa[-5].data, 7'(n * 13 + 7));
      `checkh(if10.wa[3].data, 7'(n * 13 + 8));
      `checkh(if10.sa[7].c.data, 7'(n * 13 + 9));
      `checkh(t1.tdata, 7'(n * 13 + 10));
      `checkh(if10.tt.data, 7'(n * 13 + 11));
    end
  end

  my_if8 if8 ();
  logic [6:0] o8a, o8b;
  assign if8.b = 7'h55;
  mod8 mod8i (
      .i(if8),
      .oa(o8a),
      .ob(o8b)
  );
  initial begin
    #1;
    `checkh(o8a, 7'h55);
    `checkh(o8b, 7'h55);
  end

  my_if7 if7 ();
  logic [6:0] o7q;
  assign if7.inner.s = 7'h33, if7.z = 7'h44;
  mod7 mod7i (
      .i(if7),
      .oq(o7q)
  );
  initial begin
    #1;
    `checkh(o7q, 7'h33);
  end

  my_if5 if5a ();
  my_if5 if5b ();
  my_if5 if5arr[3:1] ();
  mod5 mod5a (.i(if5a));
  mod5 mod5b (.i(if5b));
  mod5 mod5arr3 (.i(if5arr[3]));
  mod5 mod5arr1 (.i(if5arr[1]));
  initial begin
    for (int n = 0; n < 4; ++n) begin
      if5a.d = 7'(n * 3 + 1);
      if5b.d = 7'(n * 5 + 2);
      if5arr[3].d = 7'(n * 7 + 3);
      if5arr[1].d = 7'(n * 11 + 4);
      #1;
      `checkh(if5a.q, 7'(n * 3 + 2));
      `checkh(if5b.q, 7'(n * 5 + 3));
      `checkh(if5arr[3].q, 7'(n * 7 + 4));
      `checkh(if5arr[1].q, 7'(n * 11 + 5));
    end
  end

  initial begin
    #1;
    `checkh(myIf.sig_b, 8'h42);  // mp1: b = a
    `checkh(myIf.sig_d, 8'hAB);  // mp2: b = a
    `checkh(myIf.sig_f, 8'hCD);  // mp3: f = sig_e
    `checkh(myIf.m3, 8'hFF);  // mp4: out = in1 ^ in2
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
