// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forces of input ports to nets a clocking block drives, selected by a variable, each mechanism
// of the check of their writers in its own instance, by its parameter
interface force_mech_src_if #(
    parameter int KIND = 0
) (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_mech_any_src_if #(
    parameter int KIND = 0
) (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(clk);
    output data;
  endclocking
endinterface

interface force_mech_bit_src_if #(
    parameter int KIND = 0
) (
    input logic [1:0] clk
);
  wire [6:0] data;
  clocking cb @(posedge clk[0]);
    output data;
  endclocking
endinterface

interface force_mech_pub_src_if #(
    parameter int KIND = 0
) (
    input logic clk
);
  wire [6:0] data  /*verilator public_flat_rw*/;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_mech_iff_src_if #(
    parameter int KIND = 0
) (
    input logic clk,
    input logic en
);
  wire [6:0] data;
  clocking cb @(posedge clk iff en);
    output #1 data;
  endclocking
endinterface

interface force_mech_in_if (
    input logic clk,
    input wire [6:0] s
);
  clocking cb @(posedge clk);
    input #0 s;
  endclocking
endinterface

interface force_mech_task_src_if #(
    parameter int KIND = 0
) (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
  task drive();
    cb.data <= 'z;
  endtask
endinterface

interface force_mech_in2_if (
    input logic clk,
    input wire [6:0] s
);
  clocking cb @(posedge clk);
    input s;
  endclocking
endinterface

interface force_mech_vc4_if;
  logic c;
endinterface

interface force_mech_io_if (
    inout wire c,
    input wire [6:0] b
);
  assign c = b[0];
endinterface

interface force_mech_fiff_src_if #(
    parameter int KIND = 0
) (
    input logic clk,
    input logic en
);
  wire [6:0] data;
  clocking cb @(posedge clk iff en);
    output data;
  endclocking
endinterface

interface force_mech_vc_if;
  logic c;
endinterface

interface force_mech_vc2_if;
  logic c;
endinterface

interface force_mech_vc3_if;
  logic c;
endinterface

interface force_mech_viff_src_if #(
    parameter int KIND = 0
) (
    input logic clk,
    force_mech_vc3_if vif
);
  wire [6:0] data;
  clocking cb @(posedge clk iff vif.c);
    output data;
  endclocking
endinterface

interface force_mech_vif_src_if #(
    parameter int KIND = 0
) (
    force_mech_vc2_if vif
);
  wire [6:0] data;
  clocking cb @(posedge vif.c);
    output data;
  endclocking
endinterface

interface force_mech_in1_if (
    input logic clk,
    input wire [6:0] s
);
  clocking cb @(posedge clk);
    input s;
  endclocking
endinterface

interface force_mech_qnet_if (
    input logic clk
);
  wire [6:0] q;
  clocking cb @(posedge clk);
    output q;
  endclocking
endinterface

interface force_mech_q_if (
    input logic clk
);
  logic [6:0] q;
  clocking cb @(posedge clk);
    output q;
  endclocking
endinterface

interface force_mech_sel_if;
  logic sel;
endinterface

package force_mech_pkg;
  typedef class RdDerived;
  class SelDriver;
    virtual force_mech_sel_if vif;
    task run();
      vif.sel = 1'b0;
      #1 vif.sel = 1'b1;
    endtask
  endclass
  class Toggler;
    static logic value = 1'b0;
    static function void flip();
      value = ~value;
    endfunction
  endclass
  typedef class OverTicker;
  class Ticker;
    virtual function void tick();
    endfunction
    static function Ticker create();
      OverTicker over = new;
      return over;
    endfunction
  endclass
  class OverTicker extends Ticker;
    static logic value = 1'b0;
    virtual function void tick();
      value = ~value;
    endfunction
  endclass
  class StaticCfg;
    rand logic en;
    constraint c_en {en == 1'b1;}
  endclass
  class CtorBase;
    static logic en = 1'b0;
    function new();
      en = ~en;
    endfunction
  endclass
  class CtorDerived extends CtorBase;
  endclass
  typedef class HookDerived;
  class HookBase;
    rand logic v;
    static function HookBase make();
      HookDerived derived = new;
      return derived;
    endfunction
  endclass
  class HookDerived extends HookBase;
    static logic en = 1'b0;
    function void post_randomize();
      en = ~en;
    endfunction
  endclass
  class SelfRand;
    static logic en = 1'b0;
    rand logic v;
    function void post_randomize();
      en = ~en;
    endfunction
    function void go();
      void'(randomize());
    endfunction
  endclass
  class ShadowBase;
    function void run();
    endfunction
  endclass
  class ShadowDerived extends ShadowBase;
    static logic en = 1'b0;
    function void run();
      en = 1'b1;
    endfunction
  endclass
  class SuperBase;
    virtual function void run();
    endfunction
  endclass
  class SuperDerived extends SuperBase;
    static logic en = 1'b0;
    virtual function void run();
      en = 1'b1;
    endfunction
    function void call_parent();
      super.run();
    endfunction
  endclass
  class RandPair;
    rand logic control;
    rand logic spare;
  endclass
  class RandOther;
    rand logic control;
    rand logic spare;
  endclass
  class RdBase;
    virtual function logic rd(logic [6:0] v);
      return 1'b1;
    endfunction
    static function RdBase make();
      RdDerived derived = new;
      return derived;
    endfunction
  endclass
  class RdDerived extends RdBase;
    virtual function logic rd(logic [6:0] v);
      return v[0];
    endfunction
  endclass
  class Inert;
    static rand logic en = 1'b1;
  endclass
  class BaseEnInit;
    static logic en = 1'b0;
    int ready = set_en();
    static function int set_en();
      en = 1'b1;
      return 1;
    endfunction
  endclass
  class DerivedEn extends BaseEnInit;
  endclass
  class CgTick;
    static logic value = 1'b0;
    static function int tick();
      value = ~value;
      return 0;
    endfunction
  endclass
  class MonitorInit;
    int count;
    virtual function void initialize();
      count = 0;
    endfunction
  endclass
  class ClkConfig;
    static logic en = 1'b0;
    virtual function void initialize();
      en = 1'b1;
    endfunction
  endclass
  virtual class Component;
    pure virtual function void build_phase();
  endclass
  class ClkEnv extends Component;
    ClkConfig cfg;
    virtual function void build_phase();
      cfg = new;
      cfg.initialize();
    endfunction
  endclass
  class StaticEn;
    static logic en = 1'b0;
    static function void enable();
      en = 1'b1;
    endfunction
  endclass
  class CtorEn;
    static logic en = 1'b0;
    function new();
      en = 1'b1;
    endfunction
  endclass
  class HeldEn;
    static logic en = 1'b0;
    function new();
      en = 1'b1;
    endfunction
  endclass
  class Holder;
    HeldEn held = new;
  endclass
  class Unrelated;
    int count;
    function new();
      count = 1;
    endfunction
  endclass
  class FinalToggler;
    static logic value = 1'b0;
    static function void flip();
      value = ~value;
    endfunction
  endclass
  class AssertToggler;
    static logic value = 1'b0;
    static function void flip();
      value = ~value;
    endfunction
  endclass
  class Chain;
    static logic value = 1'b0;
    static function void inner();
      value = ~value;
    endfunction
    static function void mid2();
      inner();
    endfunction
    static function void mid1();
      mid2();
    endfunction
    static function void mid0();
      mid1();
    endfunction
    static function void outer();
      mid0();
    endfunction
  endclass
endpackage

interface force_mech_cnt_buf (
    input wire i,
    output wire o
);
  assign o = i;
endinterface

interface force_mech_pass_buf (
    input wire i,
    output wire o
);
  assign o = i;
endinterface

interface force_mech_buf (
    input wire i,
    output wire o
);
  assign o = i;
endinterface

interface force_mech_cycle_if (
    input wire c
);
  logic k = 1'b0;
  default clocking dcb @(posedge c);
  endclocking
  always begin
    ##1;
    k = ~k;
  end
endinterface

interface force_mech_dpi_if;
  bit en;
  function void force_mech_set_en();
    en = 1'b1;
  endfunction
  export "DPI-C" function force_mech_set_en;
  initial force_mech_set_en();
endinterface

// The force of each mechanism: to a net clocking block SRC drives, high impedance where SEL, else
// VALUE; or, for _INV, the forced port where SEL, else high impedance
`define FORCE_MECH_SOURCE(SRC, SEL, VALUE) \
    SRC #(KIND) src (.clk(clk)); \
    assign src.data = SEL ? 'z : VALUE; \
    initial begin \
      wait (go); \
      force data = src.data; \
    end
`define FORCE_MECH_SOURCE_INV(SRC, SEL) \
    SRC #(KIND) src (.clk(clk)); \
    assign src.data = SEL ? data : 'z; \
    initial begin \
      wait (go); \
      force data = src.data; \
    end

interface force_mech_if #(
    parameter int KIND = 0
) (
    input logic tb_clk,
    input logic ext,
    input logic go,
    input wire [6:0] data
);
  if (KIND == 0) begin : g
    // Collapsing: selector set once
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 1) begin : g
    // Collapsing: selector set to a parameter
    localparam bit ON = 1'b1;
    logic sel;
    initial sel = ON;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 2) begin : g
    // Collapsing: selector set to an enumeration item
    typedef enum bit {OFF, ON} onoff_t;
    logic sel;
    initial sel = ON;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 3) begin : g
    // Separate: selector set to x, selecting the forced port
    logic sel;
    initial sel = 1'bx;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE_INV(force_mech_src_if, sel)
  end else if (KIND == 4) begin : g
    // Separate: public selector
    logic sel  /*verilator public_flat_rw*/;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 5) begin : g
    // Separate: forceable selector
    logic sel  /*verilator forceable*/;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 6) begin : g
    // Separate: aliased selector
    wire sel, sel_b;
    alias sel = sel_b;
    assign sel_b = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 7) begin : g
    // Collapsing: selector an initial block forces to a constant
    logic sel;
    initial force sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 8) begin : g
    // Separate: selector class code sets through a virtual interface to two values
    force_mech_sel_if s ();
    force_mech_pkg::SelDriver d;
    initial begin
      d = new;
      d.vif = s;
      d.run();
    end
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, s.sel, data)
  end else if (KIND == 9 || KIND == 22) begin : g
    // Separate: clock from a port, connected to the forced net or to the design top
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = ext;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 10) begin : g
    // Separate: clock from an instance output made from the forced port
    logic sel;
    initial sel = 1'b1;
    wire clk;
    force_mech_buf b (
        .i(data[0]),
        .o(clk)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 11) begin : g
    // Separate: clock gated by a function an untimed process calls
    logic sel;
    initial sel = 1'b1;
    logic clk, en;
    function automatic void set_en(logic v);
      en = v;
    endfunction
    always @(data) set_en(data[1]);
    assign clk = tb_clk & en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 12) begin : g
    // Separate: clock a class method writes, called from an untimed process
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always @(data) force_mech_pkg::Toggler::flip();
    assign clk = force_mech_pkg::Toggler::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 13) begin : g
    // Separate: clock a process with a cycle delay writes
    logic sel;
    initial sel = 1'b1;
    wire clk;
    force_mech_cycle_if cy (.c(data[2]));
    assign clk = cy.k;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 14) begin : g
    // Separate: clocking block on any change of its clock
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_any_src_if, sel, data)
  end else if (KIND == 15) begin : g
    // Separate: clocking block on an edge of a bit of a vector
    logic sel;
    initial sel = 1'b1;
    logic [1:0] clk;
    assign clk = {1'b0, tb_clk};
    `FORCE_MECH_SOURCE(force_mech_bit_src_if, sel, data)
  end else if (KIND == 16) begin : g
    // Collapsing: clock from a divider
    logic sel;
    initial sel = 1'b1;
    logic clk;
    logic div = 1'b0;
    always @(posedge tb_clk) div <= ~div;
    assign clk = div;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 17) begin : g
    // Collapsing: clock from a generator that waits before its delays
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always begin
      wait (go);
      forever begin
        #5 clk = 1'b1;
        #5 clk = 1'b0;
      end
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 18) begin : g
    // Collapsing: clock gated by a variable a DPI export writes, called only by initial blocks,
    // no DPI import called
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_dpi_if dpi ();
    assign clk = tb_clk & dpi.en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 19) begin : g
    // Separate: clock made from the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = data[6];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 20) begin : g
    // Separate: clock made from the forced port by an always_comb
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always_comb clk = data[5];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 21) begin : g
    // Separate: clock gated by an enable made from the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    wire en;
    assign en = data[0];
    assign clk = tb_clk & en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 23) begin : g
    // Collapsing: operand only a clocking block writes
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    force_mech_q_if q (.clk(tb_clk));
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, q.q)
  end else if (KIND == 24) begin : g
    // Separate: clock of a method a called method calls, from an untimed process
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always @(data) force_mech_pkg::Chain::outer();
    assign clk = force_mech_pkg::Chain::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 25) begin : g
    // Separate: public force value
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_pub_src_if, sel, data)
  end else if (KIND == 26) begin : g
    // Separate: selector set once, but first by a process on the forced port
    bit sel = 1'b0;
    always @(posedge data[0]) sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE_INV(force_mech_src_if, sel)
  end else if (KIND == 27) begin : g
    // Separate: clock a process on the forced port writes before a conditional delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    bit gate;
    always @(data) begin
      clk = ~clk;
      if (gate) #1;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 28) begin : g
    // Separate: clock a process on the testbench clock writes from the forced port after a zero
    // delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always @(posedge tb_clk) #0 clk = data[0];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 29) begin : g
    // Separate: clocking event qualified by the forced port
    logic sel;
    initial sel = 1'b1;
    force_mech_iff_src_if #(KIND) src (
        .clk(tb_clk),
        .en(data[3])
    );
    assign src.data = sel ? 'z : data;
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 30) begin : g
    // Collapsing: clock a process waiting on edges of the testbench clock writes
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      @(posedge tb_clk);
      clk = ~clk;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 31) begin : g
    // Separate: operand a clocking block samples from the forced port within the time step
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    force_mech_in_if in (
        .clk(tb_clk),
        .s(data)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, in.cb.s)
  end else if (KIND == 32) begin : g
    // Separate: clock an always_comb writes that also reads the forced port, by declaration
    logic sel;
    initial sel = 1'b1;
    logic clk, unrelated;
    always_comb begin
      clk = tb_clk;
      unrelated = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 33) begin : g
    // Separate: clock an override writes, called through its base class from an untimed process
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::Ticker ticker = force_mech_pkg::Ticker::create();
    always @(data) ticker.tick();
    assign clk = force_mech_pkg::OverTicker::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 34) begin : g
    // Separate: four-state selector set to zero by a process on the forced port
    logic sel;
    always @(posedge data[0]) sel = 1'b0;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE_INV(force_mech_src_if, sel)
  end else if (KIND == 35) begin : g
    // Collapsing: two-state selector set to its default zero by a process on the forced port
    bit sel;
    always @(posedge data[0]) sel = 1'b0;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE_INV(force_mech_src_if, sel)
  end else if (KIND == 36) begin : g
    // Separate: clock a process with a delay writes after waiting on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      wait (data[1]);
      #1 clk = ~clk;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 37) begin : g
    // Separate: clock a process with a delay writes after a task waits on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    task automatic wait_data();
      @(data);
    endtask
    always begin
      #1;
      wait_data();
      clk = ~clk;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 38) begin : g
    // Separate: clock a process with a delay writes after a task waits on an event the forced
    // port triggers
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    event ev;
    always @(data) ->ev;
    task automatic wait_ev();
      @(ev);
    endtask
    always begin
      #1;
      forever begin
        wait_ev();
        clk = ~clk;
      end
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 39) begin : g
    // Separate: clock a process with a delay writes after getting from a mailbox the forced port
    // fills
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    mailbox #(int) mbx = new;
    always @(data) void'(mbx.try_put(1));
    always begin
      int v;
      #1;
      forever begin
        mbx.get(v);
        clk = ~clk;
      end
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 40) begin : g
    // Collapsing: clock gated by a function without side effects
    logic sel;
    initial sel = 1'b1;
    logic clk;
    logic en = 1'b1;
    function automatic logic gate_clock(logic c, logic e);
      return c & e;
    endfunction
    assign clk = gate_clock(tb_clk, en);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 41) begin : g
    // Separate: clock gated by a function reading the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    function automatic logic gate_clock(logic c);
      return c & data[0];
    endfunction
    assign clk = gate_clock(tb_clk);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 42) begin : g
    // Separate: clock gated by a function calling a function reading the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    function automatic logic data_bit();
      return data[0];
    endfunction
    function automatic logic gate_clock(logic c);
      return c & data_bit();
    endfunction
    assign clk = gate_clock(tb_clk);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 43) begin : g
    // Separate: clock a process on the testbench clock writes from the forced port after a delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always @(posedge tb_clk) #1 clk = data[0];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 44) begin : g
    // Separate: clock a class method writes, called from a final block
    logic sel;
    initial sel = 1'b1;
    logic clk;
    final force_mech_pkg::FinalToggler::flip();
    assign clk = force_mech_pkg::FinalToggler::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 45) begin : g
    // Separate: clock a class method writes, called from the action of an assertion
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assert property (@(posedge tb_clk) data[0] !== 1'bx)
    else force_mech_pkg::AssertToggler::flip();
    assign clk = force_mech_pkg::AssertToggler::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 46) begin : g
    // Separate: operand a clocking block and a continuous assignment from the forced port write
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    force_mech_qnet_if q (.clk(tb_clk));
    assign q.q = data;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, q.q)
  end else if (KIND == 47) begin : g
    // Collapsing: clock a static variable of a class with an initializer, set by a method an
    // initial block calls
    logic sel;
    initial sel = 1'b1;
    logic clk;
    initial force_mech_pkg::StaticEn::enable();
    assign clk = tb_clk & force_mech_pkg::StaticEn::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 48) begin : g
    // Collapsing: clock gated by what a constructor writes, with another object created by an
    // untimed process
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::CtorEn ctor_en;
    initial ctor_en = new;
    always @(data) begin
      force_mech_pkg::Unrelated unrelated;
      unrelated = new;
    end
    assign clk = tb_clk & force_mech_pkg::CtorEn::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 49) begin : g
    // Separate: clock gated by what a constructor writes, run by an initializer of an object an
    // untimed process creates
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always @(data) begin
      force_mech_pkg::Holder holder;
      holder = new;
    end
    assign clk = tb_clk & force_mech_pkg::HeldEn::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 50) begin : g
    // Collapsing: clock gated by an initialize() of a configuration from a build phase, where an
    // unrelated class's initialize() is called from a process on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::MonitorInit mon = new;
    always @(posedge data[0]) mon.initialize();
    force_mech_pkg::ClkEnv env_h;
    force_mech_pkg::Component comp;
    initial begin
      env_h = new;
      comp = env_h;
      comp.build_phase();
    end
    assign clk = tb_clk & force_mech_pkg::ClkConfig::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 51) begin : g
    // Separate: clock from a port connected to a member of a virtual interface made from the
    // forced port
    logic sel;
    initial sel = 1'b1;
    wire clk;
    force_mech_vc_if vc ();
    virtual force_mech_vc_if vif;
    initial vif = vc;
    assign vc.c = data[4];
    force_mech_buf b (
        .i(vif.c),
        .o(clk)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 52) begin : g
    // Collapsing: clocking event on a member of a virtual interface the testbench clock drives
    logic sel;
    initial sel = 1'b1;
    force_mech_vc2_if vc ();
    virtual force_mech_vc2_if vif;
    initial vif = vc;
    assign vc.c = tb_clk;
    force_mech_vif_src_if #(KIND) src (.vif(vc));
    assign src.data = sel ? 'z : data;
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 53) begin : g
    // Collapsing: operand a clocking block samples from the forced port before the time step
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    force_mech_in1_if in (
        .clk(tb_clk),
        .s(data)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, in.cb.s)
  end else if (KIND == 54) begin : g
    // Separate: clock a procedural continuous assignment makes from the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    // verilator lint_off IEEEMAYDEPRECATE
    initial assign clk = data[3];
    // verilator lint_on IEEEMAYDEPRECATE
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 55) begin : g
    // Separate: clocking output driven by a process on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    always @(data) src.cb.data <= 7'h11;
  end else if (KIND == 56) begin : g
    // Collapsing: clock gated by a function reading a variable set once
    logic sel;
    initial sel = 1'b1;
    logic clk;
    logic en = 1'b1;
    function automatic logic gate_clock(logic c);
      return c & en;
    endfunction
    assign clk = gate_clock(tb_clk);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 57) begin : g
    // Separate: clock from a function incrementing a static local
    logic sel;
    initial sel = 1'b1;
    logic clk;
    function logic count_clock(logic c);
      static int n = 0;
      n++;
      return c;
    endfunction
    assign clk = count_clock(tb_clk);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 58) begin : g
    // Separate: clock gated by what a base class initializer writes, of an object an untimed
    // process creates
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always @(data) begin
      force_mech_pkg::DerivedEn derived;
      derived = new;
    end
    assign clk = tb_clk & force_mech_pkg::BaseEnInit::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 59) begin : g
    // Separate: clock a process with a delay writes after waiting on a function reading the
    // forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    function automatic logic rd();
      return ~data[0];
    endfunction
    always begin
      #1;
      forever begin
        wait (rd() != clk);
        clk = ~clk;
      end
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 60) begin : g
    // Separate: clock a delayed continuous assignment makes from the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign #1 clk = data[0];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 61) begin : g
    // Separate: clocking event qualified by a member of a virtual interface made from the forced
    // port
    logic sel;
    initial sel = 1'b1;
    force_mech_vc3_if vc ();
    virtual force_mech_vc3_if vif;
    initial vif = vc;
    assign vc.c = data[2];
    force_mech_viff_src_if #(KIND) src (
        .clk(tb_clk),
        .vif(vc)
    );
    assign src.data = sel ? 'z : data;
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 62) begin : g
    // Separate: clock a covergroup sampled on the forced port writes
    logic sel;
    initial sel = 1'b1;
    logic clk;
    covergroup cg @(data);
      coverpoint force_mech_pkg::CgTick::tick();
    endgroup
    cg cgi = new;
    assign clk = force_mech_pkg::CgTick::value;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 63) begin : g
    // Collapsing: clocking output driven by a process on its clocking event, on the testbench
    // clock
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    always @(src.cb) src.cb.data <= 'z;
  end else if (KIND == 64) begin : g
    // Separate: clocking output driven by a process waiting on a function reading the forced
    // port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    function automatic logic guard();
      return data[0];
    endfunction
    always @(guard()) src.cb.data <= 'z;
  end else if (KIND == 65) begin : g
    // Separate: clocking output driven by a process on the clocking event qualified by a
    // function reading the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    function automatic logic guard();
      return data[0];
    endfunction
    // verilator lint_off SIDEEFFECT
    always @(src.cb iff guard()) src.cb.data <= 'z;
    // verilator lint_on SIDEEFFECT
  end else if (KIND == 66) begin : g
    // Separate: clocking output driven by an always_comb reading the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    logic [6:0] drv;
    always_comb begin
      drv = data;
      src.cb.data <= 'z;
    end
  end else if (KIND == 67) begin : g
    // Separate: clock an initial block forces to an expression of the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    initial force clk = data[1];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 68) begin : g
    // Collapsing: clock an initial block forces to the testbench clock
    logic sel;
    initial sel = 1'b1;
    logic clk;
    initial force clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 69) begin : g
    // Collapsing: clock a procedural continuous assignment makes from the testbench clock
    logic sel;
    initial sel = 1'b1;
    logic clk;
    // verilator lint_off IEEEMAYDEPRECATE
    initial assign clk = tb_clk;
    // verilator lint_on IEEEMAYDEPRECATE
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 70) begin : g
    // Separate: clock from a virtual function an override of which reads the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::RdBase rd_h;
    initial rd_h = force_mech_pkg::RdBase::make();
    always @(tb_clk) clk = tb_clk & rd_h.rd(data);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 71) begin : g
    // Collapsing: clock gated by a random variable of a class that is never randomized
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::Inert inert = new;
    assign clk = tb_clk & force_mech_pkg::Inert::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 72) begin : g
    // Separate: clocking output driven from an interface task a process on the forced port calls
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    force_mech_task_src_if #(KIND) src (.clk(clk));
    assign src.data = sel ? 'z : data;
    initial begin
      wait (go);
      force data = src.data;
    end
    always @(data) src.drive();
  end else if (KIND == 73) begin : g
    // Separate: clock from a port connected to a function of the forced port
    logic sel;
    initial sel = 1'b1;
    wire clk;
    function automatic logic fclk(logic b);
      return b;
    endfunction
    force_mech_buf b (
        .i(fclk(data[0])),
        .o(clk)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 74) begin : g
    // Separate: clocking output driven by a process on a clocking block clocked from the forced
    // port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    assign clk = tb_clk;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
    force_mech_in2_if in (
        .clk(data[5]),
        .s(data)
    );
    always @(in.cb) src.cb.data <= 'z;
  end else if (KIND == 75) begin : g
    // Separate: clock a process on a member of a virtual interface made from the forced port
    // writes
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_vc4_if vc ();
    virtual force_mech_vc4_if vif;
    initial vif = vc;
    always @(data) vc.c = data[0];
    always @(vif.c) clk = vif.c;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 76) begin : g
    // Separate: clock from an inout port made from the forced port
    logic sel;
    initial sel = 1'b1;
    wire clk;
    force_mech_io_if io (
        .c(clk),
        .b(data)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 77) begin : g
    // Separate: clock an initial block forces, after a delay, from the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    initial #1 force clk = data[0];
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 78) begin : g
    // Separate: clock a process writes after a delay that may be zero, chosen by the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      clk = !clk;
      #((data === 7'h55) ? 0 : 1);
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 79) begin : g
    // Separate: clock a process writes after a branch choosing a zero delay by the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      if (data === 7'h55) #0;
      else #1;
      clk = !clk;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 80) begin : g
    // Separate: clock a process writes from the forced port after a positive constant delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1 clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 81) begin : g
    // Separate: clock a force installed on edges of the forced port sets
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    logic one = 1'b1;
    always @(posedge data[0]) force clk = one;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 82) begin : g
    // Collapsing: clock a derived class writes in a method that is not virtual, called through
    // the base class by a process on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::ShadowBase sb = new;
    force_mech_pkg::ShadowDerived sd = new;
    always @(data) sb.run();
    initial sd.run();
    assign clk = tb_clk & force_mech_pkg::ShadowDerived::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 83) begin : g
    // Collapsing: clock an override writes, where a process on the forced port calls the base
    // method through super
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::SuperDerived sp = new;
    always @(data) sp.call_parent();
    initial sp.run();
    assign clk = tb_clk & force_mech_pkg::SuperDerived::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 84) begin : g
    // Separate: clock from a member a process on the forced port randomizes in an explicit list
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::RandPair rp = new;
    always @(data) void'(rp.randomize(control));
    assign clk = tb_clk & rp.control;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 85) begin : g
    // Collapsing: clock from a member, where a process on the forced port randomizes only
    // another member
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::RandOther rp = new;
    initial rp.control = 1'b1;
    always @(data) void'(rp.randomize(spare));
    assign clk = tb_clk & rp.control;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 86) begin : g
    // Collapsing: clock from a port connected to a function without side effects of the
    // testbench clock
    logic sel;
    initial sel = 1'b1;
    wire clk;
    function automatic logic pass(logic v);
      return v;
    endfunction
    force_mech_pass_buf b (
        .i(pass(tb_clk)),
        .o(clk)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 87) begin : g
    // Collapsing: clocking event qualified by a function without side effects of a variable set
    // once
    logic sel;
    initial sel = 1'b1;
    logic en = 1'b1;
    function automatic logic guard();
      return en;
    endfunction
    force_mech_fiff_src_if #(KIND) src (
        .clk(tb_clk),
        .en(guard())
    );
    assign src.data = sel ? 'z : data;
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 88) begin : g
    // Separate: clock a task a process on the forced port calls forces to a constant
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    task automatic flip();
      if (clk) force clk = 1'b0;
      else force clk = 1'b1;
    endtask
    always @(data) flip();
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 89) begin : g
    // Separate: clock a process writes from the forced port after a delay of a variable
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    int dly = 1;
    always begin
      #(dly) clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 90) begin : g
    // Separate: clock a process writes from the forced port after a delay on one branch only
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    bit gate = 1'b1;
    always @(posedge tb_clk) begin
      if (gate) #1;
      clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 91) begin : g
    // Separate: clock a process writes from the forced port after a delay and an event
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      @(posedge tb_clk);
      clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 92) begin : g
    // Separate: clock a process writes from the forced port after a delay and a wait
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      wait (tb_clk);
      clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 93) begin : g
    // Separate: clock a process writes from the forced port after a delay and a loop of events
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      repeat (2) @(posedge tb_clk);
      clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 94) begin : g
    // Separate: clock the constructor of a base class writes, of an object a process on the
    // forced port creates
    logic sel;
    initial sel = 1'b1;
    logic clk;
    always @(data) begin
      force_mech_pkg::CtorDerived cd;
      cd = new;
    end
    assign clk = tb_clk & force_mech_pkg::CtorBase::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 95) begin : g
    // Separate: clock a post_randomize of a derived class writes, randomized through the base
    // class by a process on the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::HookBase hb;
    initial hb = force_mech_pkg::HookBase::make();
    always @(data) void'(hb.randomize());
    assign clk = tb_clk & force_mech_pkg::HookDerived::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 96) begin : g
    // Separate: clock a post_randomize writes, randomized from within the class by a process on
    // the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::SelfRand sr = new;
    always @(data) sr.go();
    assign clk = tb_clk & force_mech_pkg::SelfRand::en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 97) begin : g
    // Separate: clock an initial block forces to a function with side effects of the testbench
    // clock
    logic sel;
    initial sel = 1'b1;
    logic clk;
    function logic count_clk(logic c);
      static int n = 0;
      n++;
      return c;
    endfunction
    initial force clk = count_clk(tb_clk);
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 98) begin : g
    // Separate: clock from a port connected to a function with side effects of the testbench
    // clock
    logic sel;
    initial sel = 1'b1;
    wire clk;
    function logic count_clk(logic c);
      static int n = 0;
      n++;
      return c;
    endfunction
    force_mech_cnt_buf b (
        .i(count_clk(tb_clk)),
        .o(clk)
    );
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 99) begin : g
    // Collapsing: clock gated by a variable an initial block randomizes
    logic sel;
    initial sel = 1'b1;
    logic clk;
    logic en;
    initial void'(std::randomize(en) with {en == 1'b1;});
    assign clk = tb_clk & en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 100) begin : g
    // Collapsing: clock gated by a member a static initializer randomizes
    logic sel;
    initial sel = 1'b1;
    logic clk;
    force_mech_pkg::StaticCfg scfg = new;
    int scfg_ok = scfg.randomize();
    assign clk = tb_clk & scfg.en;
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 101) begin : g
    // Separate: clock a process writes after a delay rounding to no time, then a delay chosen by
    // the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #0.0001;
      clk = !clk;
      if (data !== 7'h55) #1;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 102) begin : g
    // Separate: clocking block output a process drives after a delay chosen by the forced port
    logic sel;
    initial sel = 1'b1;
    force_mech_src_if #(KIND) src (.clk(tb_clk));
    assign src.data = sel ? 'z : data;
    always begin
      #((data === 7'h55) ? 0 : 1);
      src.cb.data <= 7'h2a;
    end
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 103) begin : g
    // Separate: clock a loop after a positive delay writes while the forced port selects
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      clk = 1'b1;
      #0;
      while (data === 7'h55) begin
        clk = 1'b0;
        #0;
        clk = 1'b1;
        #0;
      end
      clk = 1'b0;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 104) begin : g
    // Separate: clock a process writes from the forced port after a delay and a wait for its
    // forked processes
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      fork
        @(posedge tb_clk);
      join_none
      #1;
      wait fork;
      clk = data[0];
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 105) begin : g
    // Separate: clock a process writes after a delay too long for the time precision, then a
    // delay chosen by the forced port
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #18446744073709551616.0;
      clk = !clk;
      if (data !== 7'h55) #1;
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 106) begin : g
    // Separate: clock an assertion's action block writes in a loop the forced port selects,
    // after a delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      assert (clk == 1'b0) begin
        clk = 1'b1;
        #0;
        while (data === 7'h55) begin
          clk = 1'b0;
          #0;
          clk = 1'b1;
          #0;
        end
        clk = 1'b0;
      end
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 107) begin : g
    // Separate: clock a randcase item writes in a loop the forced port selects, after a delay
    logic sel;
    initial sel = 1'b1;
    logic clk = 1'b0;
    always begin
      #1;
      randcase
        1: begin
          clk = 1'b1;
          #0;
          while (data === 7'h55) begin
            clk = 1'b0;
            #0;
            clk = 1'b1;
            #0;
          end
          clk = 1'b0;
        end
      endcase
    end
    `FORCE_MECH_SOURCE(force_mech_src_if, sel, data)
  end else if (KIND == 108) begin : g
    // Separate: clocking block output a process drives after an event control chosen by the
    // forced port
    logic sel;
    initial sel = 1'b1;
    force_mech_src_if #(KIND) src (.clk(tb_clk));
    assign src.data = sel ? 'z : data;
    always begin
      if (data === 7'h55) @(posedge tb_clk);
      else #1;
      src.cb.data <= 7'h2a;
    end
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 109) begin : g
    // Separate: clocking block output a process on the testbench clock drives when the forced
    // port allows
    logic sel;
    initial sel = 1'b1;
    force_mech_src_if #(KIND) src (.clk(tb_clk));
    assign src.data = sel ? 'z : data;
    always @(posedge tb_clk)
      if (data !== 7'h55) src.cb.data <= 7'h2a;
    initial begin
      wait (go);
      force data = src.data;
    end
  end else if (KIND == 110) begin : g
    // Separate: clocking block output a process drives after a task waits on the forced port
    logic sel;
    initial sel = 1'b1;
    force_mech_src_if #(KIND) src (.clk(tb_clk));
    assign src.data = sel ? 'z : data;
    task automatic wait_data();
      wait (data !== 7'h55);
    endtask
    always @(posedge tb_clk) begin
      wait_data();
      src.cb.data <= 7'h2a;
    end
    initial begin
      wait (go);
      force data = src.data;
    end
  end
endinterface

`undef FORCE_MECH_SOURCE
`undef FORCE_MECH_SOURCE_INV

// A force of one bit of an input port from another bit of the same port, which its connection
// drives from the forced bit
module force_partial_child (
    input wire [1:0] p
);
  bit off;
  wire rhs = off ? 1'bz : p[1];
  initial begin
    #1;
    force p[0] = rhs;
    #2;
    release p[0];
  end
endmodule

// A force and release of an input port that design code installs on changes of the net the
// port is connected to
interface force_inst_dep_src_if;
  wire [6:0] d;
  assign d = 'z;
endinterface

module force_inst_dep_child (
    input wire [6:0] p
);
  wire b0 = t.id_net[0];
  always @(b0)
    if ($realtime >= 2) begin
      if (b0) force p = t.id_src.d;
      else release p;
    end
endmodule

// A release of an input port within a concatenation, on changes of the net the port is
// connected to
module force_release_cat_child (
    input wire [6:0] p
);
  bit off;
  wire [6:0] d = off ? 'z : 7'h54;
  wire dummy = 1'b1;
  wire b0 = t.rc_net[0];
  initial #2 force p = d;
  always @(negedge b0) release {p, dummy};
endmodule

// A force of part of an input port within a concatenation, on changes of the net the port is
// connected to
module force_force_cat_child (
    input wire [6:0] p
);
  bit off;
  wire [6:0] d = off ? 'z : 7'h54;
  wire dummy = 1'b1;
  wire b0 = t.fc_net[0];
  initial #2 force p = d;
  always @(negedge b0) force {p[6], dummy} = 2'b11;
endmodule

// A clocking block output a process drives after a cycle delay of a default clocking on a clock
// made from the forced connection
module force_cycle_drv_top;
  logic [6:0] raw = 7'h52;
  wire [6:0] bus = raw;
  force_cycle_drv_child fc (.p(bus));
  bit tick;
  always #0.5 tick = !tick;
  bit start;
  initial #0.2 start = 1;
  wire gateclk = start ^ bus[0];
  default clocking gate @(edge gateclk);
  endclocking
  logic [6:0] d;
  clocking cb @(posedge tick);
    output d;
  endclocking
  int n;
  always begin
    ##1;
    ++n;
    cb.d <= n[0] ? 7'h55 : 7'h54;
  end
endmodule

module force_cycle_drv_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_cycle_drv_top.d;
endmodule

// Forces of an input port to a net a clocking block drives, while design code releases the
// connection, or forces part of it, on its changes
// verilator lint_off MULTIDRIVEN
interface force_conn_src_if (
    input bit clk
);
  wire [6:0] d;
  assign d = 'z;
  clocking cb @(posedge clk);
    output d;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

module force_conn_rel_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_conn_rel_child f (.p(bus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  int n;
  always @(bus) begin
    ++n;
    release bus;
  end
  initial begin
    #3.5;
    `checkh(f.p, 7'h2a);
    `checkh(n, 0);
  end
endmodule

module force_conn_rel_child (
    input wire [6:0] p
);
  initial #2 force p = force_conn_rel_top.s.d;
endmodule

module force_conn_slice_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_conn_slice_child f (.p(bus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  int n;
  always @(negedge bus[0]) begin
    ++n;
    force bus[6] = 1'b1;
  end
  initial begin
    #4.5;
    `checkh(f.p, 7'h2a);
    `checkh(n, 0);
  end
endmodule

module force_conn_slice_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_conn_slice_top.s.d;
endmodule

// The same, with the connection forced in part upstream of a module between, or forced in part
// or released through an inout port of another instance on it, or released by testbench code
module force_conn_chain_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_conn_mid h (.m(bus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  int n;
  always @(negedge bus[0]) begin
    ++n;
    force bus[6] = 1'b1;
  end
  initial begin
    #4.5;
    `checkh(h.f.p, 7'h2a);
    `checkh(n, 0);
  end
endmodule

module force_conn_mid (
    input wire [6:0] m
);
  force_conn_chain_child f (.p(m));
endmodule

module force_conn_chain_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_conn_chain_top.s.d;
endmodule

module force_conn_peer_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  int n, rn;
  force_conn_peer i (
      .peer(bus),
      .n(n)
  );
  force_conn_peer_child f (.p(bus));
  wire [6:0] rbus = raw;
  force_conn_peer_rel ri (
      .peer(rbus),
      .n(rn)
  );
  force_conn_peer_rel_child rf (.p(rbus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #4.5;
    `checkh(f.p, 7'h2a);
    `checkh(n, 0);
    `checkh(rf.p, 7'h2a);
    `checkh(rn, 0);
  end
endmodule

module force_conn_peer (
    inout wire [6:0] peer,
    output int n
);
  always @(negedge peer[0]) begin
    ++n;
    force peer[6] = 1'b1;
  end
endmodule

module force_conn_peer_rel (
    inout wire [6:0] peer,
    output int n
);
  always @(negedge peer[0]) begin
    ++n;
    release peer;
  end
endmodule

module force_conn_peer_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_conn_peer_top.s.d;
endmodule

module force_conn_peer_rel_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_conn_peer_top.s.d;
endmodule

module force_conn_timed_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_conn_timed_child f (.p(bus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial #3 release bus;
  initial begin
    #3.2;
    `checkh(f.p, 7'h2a);
  end
endmodule

module force_conn_timed_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_conn_timed_top.s.d;
endmodule

// The same, with design code releasing or forcing in part another input or inout port on the
// connection, or the outer connection of a module between
module force_conn_sib_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] rbus = raw, pbus = raw, ibus = raw, w = raw;
  force_conn_sib_rel gr (.g(rbus));
  force_conn_sib_rel_child fr (.p(rbus));
  force_conn_sib_pforce gp (.g(pbus));
  force_conn_sib_pforce_child fp (.p(pbus));
  force_conn_inout_rel gi (.io(ibus));
  force_conn_inout_rel_child fi (.p(ibus));
  force_conn_cmid m (.bus(w));
  always @(w) release w;
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #3.5;
    `checkh(fr.p, 7'h2a);
    `checkh(fp.p, 7'h2a);
    `checkh(fi.p, 7'h2a);
    `checkh(m.f.p, 7'h2a);
  end
endmodule

module force_conn_sib_rel (
    input wire [6:0] g
);
  initial #20 force g = 7'h11;
  always @(g) release g;
endmodule

module force_conn_sib_pforce (
    input wire [6:0] g
);
  initial #20 force g = 7'h11;
  always @(negedge g[0]) force g[6] = 1'b1;
endmodule

module force_conn_inout_rel (
    inout wire [6:0] io
);
  initial #20 force io = 7'h11;
  always @(io) release io;
endmodule

module force_conn_cmid (
    input wire [6:0] bus
);
  force_conn_cmid_child f (.p(bus));
  initial #20 force bus = 7'h11;
endmodule

module force_conn_sib_rel_child (
    input wire [6:0] p
);
  initial #2 force p = force_conn_sib_top.s.d;
endmodule

module force_conn_sib_pforce_child (
    input wire [6:0] p
);
  initial #2 force p = force_conn_sib_top.s.d;
endmodule

module force_conn_inout_rel_child (
    input wire [6:0] p
);
  initial #2 force p = force_conn_sib_top.s.d;
endmodule

module force_conn_cmid_child (
    input wire [6:0] p
);
  initial #2 force p = force_conn_sib_top.s.d;
endmodule

// The same, with testbench code releasing the port of another instance of the module, or of
// another element of an instance array
module force_conn_sdecl_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw, abus = raw;
  force_conn_sdecl_child f_on (
      .p(bus),
      .run_force(1'b1)
  );
  force_conn_sdecl_child f_off (
      .p(bus),
      .run_force(1'b0)
  );
  force_conn_sdecl_arr_child fa[1:0] (
      .p(abus),
      .run_force(2'b01)
  );
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #3 release f_off.p;
    release fa[1].p;
  end
  initial begin
    #3.2;
    `checkh(f_on.p, 7'h2a);
    `checkh(fa[0].p, 7'h2a);
  end
endmodule

module force_conn_sdecl_child (
    input wire [6:0] p,
    input bit run_force
);
  initial #2.2 if (run_force) force p = force_conn_sdecl_top.s.d;
endmodule

module force_conn_sdecl_arr_child (
    input wire [6:0] p,
    input bit run_force
);
  initial #2.2 if (run_force) force p = force_conn_sdecl_top.s.d;
endmodule

// Forces of two input ports, each to a net its own clocking block drives, where a module
// connects both in one concatenation to the input port of an instance, and two outputs from one
// concatenation: the members share no bits, so both ports collapse
// verilator lint_off MULTIDRIVEN
interface force_cat_src_if #(
    parameter int W = 8
) (
    input bit clk
);
  wire [W-1:0] d;
  assign d = 'z;
  clocking cb @(posedge clk);
    output d;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

module force_cat_sub (
    input wire [11:0] p,
    output wire [11:0] q
);
  assign q = p;
endmodule

module force_cat_mid (
    input wire [7:0] a,
    input wire [3:0] b,
    output wire [7:0] x,
    output wire [3:0] y
);
  force_cat_sub u (
      .p({a, b}),
      .q({x, y})
  );
  initial begin
    #2;
    force a = force_cat_top.sa.d;
    force b = force_cat_top.sb.d;
  end
endmodule

module force_cat_top;
  logic [7:0] araw = 8'h11;
  logic [3:0] braw = 4'h2;
  wire [7:0] abus = araw;
  wire [3:0] bbus = braw;
  wire [7:0] x;
  wire [3:0] y;
  force_cat_mid m (
      .a(abus),
      .b(bbus),
      .x(x),
      .y(y)
  );
  bit clk;
  force_cat_src_if #(8) sa (.clk(clk));
  force_cat_src_if #(4) sb (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial begin
    #1;
    sa.cb.d <= 8'ha5;
    sb.cb.d <= 4'h5;
  end
  initial begin
    #3;
    `checkh(abus, 8'ha5);
    `checkh(bbus, 4'h5);
    `checkh(x, 8'ha5);
    `checkh(y, 4'h5);
  end
endmodule

// Forces of two input ports each to a net its own clocking block drives, where two instances
// of one passive monitor read the two ports: both collapse
module force_pm_monitor (
    input wire [6:0] data,
    output logic [6:0] sampled,
    input bit clk
);
  always_ff @(posedge clk) sampled <= data;
endmodule

module force_pm_dut (
    input bit clk,
    input wire [6:0] a,
    input wire [6:0] b,
    output wire [6:0] a_seen,
    output wire [6:0] b_seen
);
  force_pm_monitor ma (
      .data(a),
      .sampled(a_seen),
      .clk(clk)
  );
  force_pm_monitor mb (
      .data(b),
      .sampled(b_seen),
      .clk(clk)
  );
  initial begin
    #2.2;
    force a = force_pm_top.da.d;
    force b = force_pm_top.db.d;
  end
endmodule

module force_pm_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] ar = 7'h53, br = 7'h15;
  wire [6:0] a = ar, b = br;
  wire [6:0] a_seen, b_seen;
  force_pm_dut d (.*);
  force_conn_src_if da (.clk(clk));
  force_conn_src_if db (.clk(clk));
  initial begin
    #1;
    da.cb.d <= 7'h2a;
    db.cb.d <= 7'h4d;
  end
  initial begin
    #3.1;
    `checkh(a, 7'h2a);
    `checkh(b, 7'h4d);
  end
endmodule

// The same, with testbench code releasing the port of the instance in another instance of the
// module around it, also bound into it or an element of an array of it, or releasing a port
// connected to the forced one through a select of all of it, a concatenation of only it, or a
// pattern of only it
typedef struct packed {logic [6:0] data;} force_pl_t;

module force_nest_child (
    input wire [6:0] p,
    input bit run_force
);
  initial #2.2 if (run_force) force p = force_nest_top.s.d;
endmodule

module force_nest_wrap (
    input wire [6:0] p,
    input bit run_force
);
  force_nest_child f (
      .p(p),
      .run_force(run_force)
  );
endmodule

module force_nest_bchild (
    input wire [6:0] p,
    input bit run_force
);
  initial #2.2 if (run_force) force p = force_nest_top.s.d;
endmodule

module force_nest_bwrap (
    input wire [6:0] p,
    input bit run_force
);
endmodule

bind force_nest_bwrap force_nest_bchild f (
    .p(p),
    .run_force(run_force)
);

module force_nest_achild (
    input wire [6:0] p,
    input bit run_force
);
  initial #2.2 if (run_force) force p = force_nest_top.s.d;
endmodule

module force_nest_awrap (
    input wire [6:0] p,
    input bit run_force
);
  force_nest_achild f (
      .p(p),
      .run_force(run_force)
  );
endmodule

module force_shape_force (
    input wire [6:0] p
);
  initial #2.2 force p = force_nest_top.s.d;
endmodule

module force_shape_rel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_ocat_force (
    input wire [6:0] p
);
  initial #2.2 force p = force_nest_top.s.d;
endmodule

module force_ocat_rel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_pat_force (
    input wire force_pl_t p
);
  initial #2.2 force p = force_nest_top.s.d;
endmodule

module force_pat_rel (
    input wire force_pl_t p
);
  initial #3 release p;
endmodule

module force_nest_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw, bbus = raw, abus = raw, sbus = raw, obus = raw;
  wire force_pl_t pbus;
  assign pbus = raw;
  force_nest_wrap on_ (
      .p(bus),
      .run_force(1'b1)
  );
  force_nest_wrap off_ (
      .p(bus),
      .run_force(1'b0)
  );
  force_nest_bwrap bon (
      .p(bbus),
      .run_force(1'b1)
  );
  force_nest_bwrap boff (
      .p(bbus),
      .run_force(1'b0)
  );
  force_nest_awrap w[1:0] (
      .p(abus),
      .run_force(2'b01)
  );
  force_shape_force sf (.p(sbus));
  force_shape_rel sr (.p(sbus[6:0]));
  force_ocat_force of (.p(obus));
  force_ocat_rel orl (.p({obus}));
  force_pat_force pf (.p(pbus));
  force_pat_rel pr (.p(force_pl_t'{pbus}));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #3;
    release off_.f.p;
    release boff.f.p;
    release w[1].f.p;
  end
  initial begin
    #3.2;
    `checkh(on_.f.p, 7'h2a);
    `checkh(bon.f.p, 7'h2a);
    `checkh(w[0].f.p, 7'h2a);
    `checkh(sf.p, 7'h2a);
    `checkh(of.p, 7'h2a);
    `checkh(pf.p, 7'h2a);
  end
endmodule

// The same, with another instance of the module of the port, or another element of an array
// of it, on the same net releasing its own port; with the forced port connected through a
// select of all of the net or a concatenation of its parts; or with a module between connected
// through a select of all of the net
module force_sl_f (
    input wire [6:0] p,
    input bit run_force
);
  initial begin
    #2.2;
    if (run_force) force p = force_sl_top.s.d;
    else begin
      #0.8 release p;
    end
  end
endmodule

module force_sl_af (
    input wire [6:0] p,
    input bit run_force
);
  initial begin
    #2.2;
    if (run_force) force p = force_sl_top.s.d;
    else begin
      #0.8 release p;
    end
  end
endmodule

module force_sel_f (
    input wire [6:0] p
);
  initial #2.2 force p = force_sl_top.s.d;
endmodule

module force_cat2_f (
    input wire [6:0] p
);
  initial #2.2 force p = force_sl_top.s.d;
endmodule

module force_mid_f (
    input wire [6:0] p
);
  initial #2.2 force p = force_sl_top.s.d;
endmodule

module force_mid_m (
    input wire [6:0] b
);
  force_mid_f f (.p(b));
endmodule

module force_peer_rel (
    input wire [6:0] g
);
  initial #3 release g;
endmodule

module force_sl_top;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw, abus = raw, sbus = raw, cbus = raw, mbus = raw;
  force_sl_f f_on (
      .p(bus),
      .run_force(1'b1)
  );
  force_sl_f f_off (
      .p(bus),
      .run_force(1'b0)
  );
  force_sl_af fa[1:0] (
      .p(abus),
      .run_force(2'b01)
  );
  force_sel_f sf (.p(sbus[6:0]));
  force_peer_rel sg (.g(sbus));
  force_cat2_f cf (.p({cbus[6:3], cbus[2:0]}));
  force_peer_rel cg (.g(cbus));
  force_mid_m m (.b(mbus[6:0]));
  force_peer_rel mg (.g(mbus));
  bit clk;
  force_conn_src_if s (.clk(clk));
  initial forever #0.5 clk = !clk;
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #3.2;
    `checkh(f_on.p, 7'h2a);
    `checkh(fa[0].p, 7'h2a);
    `checkh(sf.p, 7'h2a);
    `checkh(cf.p, 7'h2a);
    `checkh(m.f.p, 7'h2a);
  end
endmodule

// Forces of the input port of a harness bound into each of two instances of a module, each to a
// net its own clocking block drives, on separate nets: both collapse
module force_bh_dut (
    input bit clk,
    input wire [6:0] din,
    output logic [6:0] q
);
  always_ff @(posedge clk) q <= din;
endmodule

module force_bh_hrn #(
    parameter logic [6:0] V = 7'h2a
) (
    input bit clk,
    input wire [6:0] din
);
  force_conn_src_if s (.clk(clk));
  initial begin
    #1 s.cb.d <= V;
    #1.2 force din = s.d;
  end
endmodule

bind force_bh_dut force_bh_hrn h (
    .clk(clk),
    .din(din)
);

module force_bh_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] r0 = 7'h53, r1 = 7'h54;
  wire [6:0] b0 = r0, b1 = r1;
  wire [6:0] q0, q1;
  force_bh_dut u0 (
      .clk(clk),
      .din(b0),
      .q(q0)
  );
  force_bh_dut u1 (
      .clk(clk),
      .din(b1),
      .q(q1)
  );
  initial begin
    #3.2;
    `checkh(b0, 7'h2a);
    `checkh(b1, 7'h2a);
  end
endmodule

// The same, with each of two instances of a wrapper forcing the port of its own child, while
// another child of the wrapper releases the wrapper's port; with two instances of a peer on the
// two nets forcing their ports; or with each of two instances of a wrapper joining the forced
// child and a releasing child through a local net
module force_rw_child (
    input bit clk,
    input wire [6:0] p,
    input wire [6:0] drive
);
  force_conn_src_if src (.clk(clk));
  initial begin
    #1 src.cb.d <= drive;
    #1.2 force p = src.d;
  end
endmodule

module force_rw_rel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_rw_wrap (
    input bit clk,
    input wire [6:0] p,
    input wire [6:0] drive
);
  force_rw_child f (
      .clk(clk),
      .p(p),
      .drive(drive)
  );
  force_rw_rel r (.p(p));
endmodule

module force_rp_child (
    input bit clk,
    input wire [6:0] p,
    input wire [6:0] drive
);
  force_conn_src_if src (.clk(clk));
  initial begin
    #1 src.cb.d <= drive;
    #1.2 force p = src.d;
  end
endmodule

module force_rp_peer (
    input wire [6:0] p
);
  initial #3 force p = 7'h11;
endmodule

module force_ud_n (
    input wire [6:0] p
);
  initial #2.2 force p = force_rw_top.s.d;
endmodule

module force_ud_m (
    input wire [6:0] g
);
  initial #3 release g;
endmodule

module force_ud_k (
    input wire [6:0] kp
);
  wire [6:0] v = kp;
  force_ud_n n (.p(v));
  force_ud_m m (.g(v));
endmodule

module force_rw_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw0 = 7'h53, raw1 = 7'h54;
  wire [6:0] bus0 = raw0, bus1 = raw1, pbus0 = raw0, pbus1 = raw1, kbus0 = raw0, kbus1 = raw1;
  force_rw_wrap w0 (
      .clk(clk),
      .p(bus0),
      .drive(7'h2a)
  );
  force_rw_wrap w1 (
      .clk(clk),
      .p(bus1),
      .drive(7'h4d)
  );
  force_rp_child f0 (
      .clk(clk),
      .p(pbus0),
      .drive(7'h2a)
  );
  force_rp_child f1 (
      .clk(clk),
      .p(pbus1),
      .drive(7'h4d)
  );
  force_rp_peer r0 (.p(pbus0));
  force_rp_peer r1 (.p(pbus1));
  force_ud_k k1 (.kp(kbus0));
  force_ud_k k2 (.kp(kbus1));
  force_conn_src_if s (.clk(clk));
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #3.2;
    `checkh(w0.f.p, 7'h2a);
    `checkh(w1.f.p, 7'h4d);
    `checkh(f0.p, 7'h2a);
    `checkh(f1.p, 7'h4d);
    `checkh(k1.n.p, 7'h2a);
  end
endmodule

// Forces of an input port to a net a clocking block drives, while a peer reads part of the net
// with constants, and of the input port of a harness bound into instances of a generate loop on
// their own nets: these collapse. Forces of an input port to the net it connects to, through a
// select of all of the net or a concatenation of its parts, which track the net.
module force_ep_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_ep_top.s.d;
endmodule

module force_ep_rel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_ga_dut (
    input bit clk,
    input wire [6:0] din,
    output logic [6:0] q
);
  always_ff @(posedge clk) q <= din;
endmodule

module force_ga_hrn (
    input bit clk,
    input wire [6:0] din
);
  force_conn_src_if s (.clk(clk));
  initial begin
    #1 s.cb.d <= 7'h2a;
    #1.2 force din = s.d;
  end
endmodule

bind force_ga_dut force_ga_hrn h (
    .clk(clk),
    .din(din)
);

module force_ss_sel (
    input wire [6:0] p
);
  initial #2.2 force p = force_ep_top.sbus;
endmodule

module force_ss_cat (
    input wire [6:0] p
);
  initial #2.2 force p = force_ep_top.cbus;
endmodule

module force_ep_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  logic [6:0] r[2] = '{7'h53, 7'h54};
  wire [6:0] bus = raw;
  force_ep_child f (.p(bus));
  force_ep_rel r0 (.p({3'b0, bus[3:0]}));
  wire [6:0] q[2];
  for (genvar i = 0; i < 2; ++i) begin : g
    wire [6:0] w = r[i];
    force_ga_dut d (
        .clk(clk),
        .din(w),
        .q(q[i])
    );
  end
  wire [6:0] sbus, cbus;
  // verilator lint_off MULTIDRIVEN
  assign sbus = 'z;
  assign cbus = 'z;
  clocking scb @(posedge clk);
    output sbus;
    output cbus;
  endclocking
  // verilator lint_on MULTIDRIVEN
  initial begin
    #1;
    scb.sbus <= 7'h2a;
    scb.cbus <= 7'h2a;
    #2;
    scb.sbus <= 7'h4d;
    scb.cbus <= 7'h4d;
  end
  force_ss_sel ssel (.p(sbus[6:0]));
  force_ss_cat scat (.p({cbus[6:3], cbus[2:0]}));
  force_conn_src_if s (.clk(clk));
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #2.8;
    `checkh(ssel.p, sbus);
    `checkh(scat.p, cbus);
    #0.4;
    `checkh(bus, 7'h2a);
    `checkh(f.p, 7'h2a);
    `checkh(g[0].w, 7'h2a);
    `checkh(g[1].w, 7'h2a);
    #1;
    `checkh(ssel.p, sbus);
    `checkh(scat.p, cbus);
  end
endmodule

// Forces of an input port to a net a clocking block drives, with connections that are a variable
// only once constant folding simplifies them, stay separate: a peer through a shift by zero
// forcing its port, the forced port through a conditional on a parameter with or without a
// peer. With a peer reading two instances' nets in one concatenation, or streaming the net, the
// ports collapse. Forces of an input port to the net it connects to through a shift by zero, or
// a conditional with equal branches, track the net.
module force_fold_fp_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.s.d;
endmodule

module force_fold_fc_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.s.d;
endmodule

module force_fold_fe_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.s.d;
endmodule

module force_fold_ft_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.s.d;
endmodule

module force_fold_peer (
    input wire [6:0] p
);
  initial #3 force p = 7'h11;
endmodule

module force_fold_cpeer (
    input wire [6:0] p
);
  initial #3 force p = 7'h11;
endmodule

module force_fold_rel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_fold_trel (
    input wire [6:0] p
);
  initial #3 release p;
endmodule

module force_fold_w_child (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.s.d;
endmodule

module force_fold_wrap (
    input wire [6:0] val
);
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_fold_w_child f (.p(bus));
endmodule

module force_fold_self_shift (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.sbus;
endmodule

module force_fold_self_mux (
    input wire [6:0] p
);
  initial #2.2 force p = force_fold_top.mbus;
endmodule

module force_fold_top;
  localparam bit EN = 1;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] pbus = raw, cbus = raw, ebus = raw, tbus = raw;
  force_fold_fp_child fp (.p(pbus));
  force_fold_peer rp (.p(pbus << 0));
  force_fold_fc_child fc (.p(EN ? cbus : '0));
  force_fold_cpeer rc (.p(cbus));
  force_fold_fe_child fe (.p(EN ? ebus : '0));
  force_fold_wrap w0 (.val(7'h2a));
  force_fold_wrap w1 (.val(7'h4d));
  force_fold_rel rx (.p({w0.bus[6:3], w1.bus[2:0]}));
  force_fold_ft_child ft (.p(tbus));
  force_fold_trel rt (.p({>>{tbus}}));
  wire [6:0] sbus, mbus;
  // verilator lint_off MULTIDRIVEN
  assign sbus = 'z;
  assign mbus = 'z;
  clocking scb @(posedge clk);
    output sbus;
    output mbus;
  endclocking
  // verilator lint_on MULTIDRIVEN
  initial begin
    #1;
    scb.sbus <= 7'h2a;
    scb.mbus <= 7'h2a;
    #2;
    scb.sbus <= 7'h4d;
    scb.mbus <= 7'h4d;
  end
  force_fold_self_shift fss (.p(sbus << 0));
  force_fold_self_mux fsm (.p(clk ? mbus : mbus));
  force_conn_src_if s (.clk(clk));
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #2.8;
    `checkh(ebus, 7'h53);
    `checkh(fe.p, 7'h2a);
    `checkh(fss.p, sbus);
    `checkh(fsm.p, mbus);
    #0.4;
    `checkh(fp.p, 7'h2a);
    `checkh(fc.p, 7'h2a);
    `checkh(w0.f.p, 7'h2a);
    `checkh(w1.f.p, 7'h2a);
    `checkh(ft.p, 7'h2a);
    #1;
    `checkh(fss.p, sbus);
    `checkh(fsm.p, mbus);
  end
endmodule

// The same, with a peer forcing its port through a shift by zero inside a passive wrapper on the
// net; and forces of an input port to a value that is a net only once constant folding
// simplifies it, a shift by zero or a conditional on a constant, which reads the port's own net:
// these stay separate
module force_lc_f (
    input wire [6:0] p
);
  initial #2.2 force p = force_lc_top.s.d;
endmodule

module force_lc_peer (
    input wire [6:0] p
);
  initial #3 force p = 7'h11;
endmodule

module force_lc_w (
    input wire [6:0] p
);
  force_lc_peer peer (.p(p << 0));
endmodule

module force_fr_shift (
    input wire [6:0] sense,
    input bit en,
    input wire [6:0] p
);
  wire [6:0] d;
  assign d = en ? ~sense : 'z;
  initial #2 force p = d << 0;
endmodule

module force_fr_cond (
    input wire [6:0] sense,
    input bit en,
    input wire [6:0] p
);
  wire [6:0] d;
  assign d = en ? ~sense : 'z;
  wire choose = 1'b1;
  initial #2 force p = choose ? d : 7'h00;
endmodule

module force_lc_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw, sbus = raw, cbus = raw;
  force_lc_f f (.p(bus));
  force_lc_w w (.p(bus));
  bit en = 1;
  force_fr_shift fs (
      .sense(sbus),
      .en(en),
      .p(sbus)
  );
  force_fr_cond fc (
      .sense(cbus),
      .en(en),
      .p(cbus)
  );
  force_conn_src_if s (.clk(clk));
  initial #1 s.cb.d <= 7'h2a;
  initial begin
    #2.8;
    `checkh(bus, 7'h53);
    `checkh(f.p, 7'h2a);
    `checkh(sbus, 7'h53);
    `checkh(fs.p, 7'h2c);
    `checkh(cbus, 7'h53);
    `checkh(fc.p, 7'h2c);
  end
endmodule

// Forces of an input port to a net a clocking block drives that stay separate: a port forced, in
// another instance, to a local variable, then to another instance's net through a shift by zero;
// a port whose force source is clocked by a variable following a net that becomes one net with a
// constant forced port only after constant folding; a port with a passive peer whose plain
// tie-off folds to a constant while another connection becomes plain; and a port whose force
// source is clocked by a variable following an inout port on its net
module force_ur_f (
    input wire [6:0] sense,
    input wire [6:0] p,
    input bit use_late
);
  logic [6:0] d;
  always_comb d = ~sense;
  initial begin
    if (!use_late) #10 force p = d;
    if (use_late) begin
      #2 force p = force_ur_top.other.d << 0;
      #2 release p;
    end
  end
endmodule

module force_ur_top;
  logic [6:0] raw = 7'h53, other_raw = 7'h11;
  wire [6:0] bus = raw, spare = other_raw;
  force_ur_f main (
      bus,
      bus,
      1'b1
  );
  force_ur_f other (
      bus,
      spare,
      1'b0
  );
  initial begin
    #3;
    `checkh(bus, 7'h53);
    `checkh(main.p, 7'h2c);
  end
endmodule

interface force_cd_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module force_cd_a (
    input wire [6:0] p
);
  initial begin
    #2 force p = force_cd_top.s.d;
    #4 release p;
  end
endmodule

module force_cd_b (
    input wire [6:0] p,
    input wire [6:0] sense,
    input bit go
);
  always @(sense or go) begin
    if (go && sense == 7'h12) force p = 7'h11;
    else release p;
  end
endmodule

module force_cd_top;
  logic [6:0] raw_w = 7'h34, raw_a = 7'h12;
  wire [6:0] w = raw_w, na = raw_a;
  bit clkv;
  always @(w) clkv = w[0];
  force_cd_src_if s (clkv);
  bit go;
  force_cd_a fa (na);
  force_cd_b fb (
      w << 0,
      na,
      go
  );
  initial begin
    #0.5 s.cb.sample <= 7'h2b;
    #0.5 go = 1;
    #2 go = 0;
    #0.2 s.cb.sample <= 7'h2a;
    #0.8 go = 1;
  end
  initial begin
    #2.5;
    `checkh(w, 7'h11);
    `checkh(na, 7'h12);
    `checkh(fa.p, 7'h2b);
    #2;
    `checkh(na, 7'h12);
    `checkh(fa.p, 7'h2a);
  end
endmodule

module force_pc_f (
    input bit clk,
    input wire [6:0] p
);
  force_conn_src_if s (.clk(clk));
  initial begin
    #1 s.cb.d <= 7'h2a;
    #1.2 force p = s.d;
    #2 release p;
  end
endmodule

module force_pc_mon (
    input wire [6:0] p
);
endmodule

module force_pc_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  wire [6:0] tied = 7'h22;
  force_pc_f f (
      clk,
      bus
  );
  force_pc_mon m0 (tied);
  force_pc_mon m1 (bus << 0);
  initial begin
    #2.8;
    `checkh(bus, 7'h53);
    `checkh(f.p, 7'h2a);
    `checkh(m1.p, 7'h53);
    `checkh(m0.p, 7'h22);
  end
endmodule

// verilator lint_off MULTIDRIVEN
interface force_iu_src_if (
    input bit clk
);
  wire [6:0] d;
  assign d = 'z;
  clocking cb @(posedge clk);
    output d;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

module force_iu_f (
    input wire [6:0] p
);
  initial begin
    #1.2 force p = force_iu_top.s.d;
    #4 release p;
  end
endmodule

module force_iu_w (
    inout wire [6:0] p
);
  bit clkv;
  always @(p) clkv = p[0];
endmodule

module force_iu_top;
  logic [6:0] raw = 7'h52;
  wire [6:0] t = raw;
  force_iu_f f (t);
  force_iu_w w (t);
  force_iu_src_if s (.clk(w.clkv));
  initial begin
    #1 s.cb.d <= 7'h2b;
    #1 raw = 7'h53;
    #1 raw = 7'h52;
    #1 s.cb.d <= 7'h2a;
    #0.1 raw = 7'h53;
  end
  initial begin
    #2.5;
    `checkh(t, 7'h53);
    `checkh(f.p, s.d);
    #2;
    `checkh(t, 7'h53);
    `checkh(f.p, s.d);
  end
endmodule

// More that stay separate: the force source of a port clocked by a variable following a net
// joined with a constant forced port only after constant folding, with a passive monitor of two
// instances on it and on another forced net; a port in a wrapper of two instances, the second
// connected through a shift by zero; a force source clocked by a process waiting on a class event
// aliased to another; and a port forced, at another place, to its source through a shift by zero
interface force_cm_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module force_cm_a (
    input wire [6:0] p
);
  initial begin
    #2 force p = force_cm_top.s.d;
    #4 release p;
  end
endmodule

module force_cm_b (
    input wire [6:0] p,
    input wire [6:0] sense,
    input bit go
);
  always @(sense or go) begin
    if (go && sense == 7'h12) force p = 7'h11;
    else release p;
  end
endmodule

module force_cm_c (
    input wire [6:0] p
);
  initial begin
    #0.2 force p = 7'h19;
    #0.1 release p;
  end
endmodule

module force_cm_mon (
    input wire [6:0] p
);
endmodule

module force_cm_top;
  logic [6:0] raw_w = 7'h34, raw_a = 7'h12, raw_c = 7'h35;
  wire [6:0] w = raw_w, na = raw_a, nc = raw_c;
  bit clkv;
  always @(w) clkv = w[0];
  force_cm_src_if s (clkv);
  bit go;
  force_cm_a fa (na);
  force_cm_b fb (
      w << 0,
      na,
      go
  );
  force_cm_c fc (nc);
  force_cm_mon mc (nc);
  force_cm_mon mw (w);
  initial begin
    #0.5 s.cb.sample <= 7'h2b;
    #0.5 go = 1;
    #2 go = 0;
    #0.2 s.cb.sample <= 7'h2a;
    #0.8 go = 1;
  end
  initial begin
    #2.5;
    `checkh(w, 7'h11);
    `checkh(na, 7'h12);
    `checkh(fa.p, 7'h2b);
    #2;
    `checkh(na, 7'h12);
    `checkh(fa.p, 7'h2a);
  end
endmodule

interface force_dp_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module force_dp_f (
    input wire [6:0] p,
    input bit clk,
    input bit go
);
  force_dp_src_if s (clk);
  initial begin
    #1 s.cb.sample <= go ? 7'h2a : 7'h37;
    #1 if (go) force p = s.d;
    #2 if (go) release p;
  end
endmodule

module force_dp_w (
    input wire [6:0] p,
    input bit clk,
    input bit go
);
  force_dp_f f (
      p,
      clk,
      go
  );
endmodule

module force_dp_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] a = raw;
  force_dp_w w0 (
      a,
      clk,
      1'b1
  );
  force_dp_w w1 (
      a << 0,
      clk,
      1'b0
  );
  initial begin
    #2.5;
    `checkh(a, 7'h53);
    `checkh(w0.f.p, 7'h2a);
    `checkh(w1.f.p, 7'h53);
  end
endmodule

interface force_ce_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module force_ce_a (
    input wire [6:0] p
);
  initial begin
    #2 force p = force_ce_top.s.d;
    #4 release p;
  end
endmodule

module force_ce_b (
    input wire [6:0] p,
    input wire [6:0] sense,
    input bit go
);
  always @(sense or go) begin
    if (go && sense == 7'h12) force p = 7'h11;
    else release p;
  end
endmodule

class force_ce_events;
  event a, b;
endclass

module force_ce_top;
  logic [6:0] raw_w = 7'h34, raw_a = 7'h12;
  wire [6:0] w = raw_w, na = raw_a;
  bit clkv, wclk;
  always @(w) wclk = w[0];
  force_ce_events ev = new;
  initial #0.1 ev.b = ev.a;
  always @(posedge wclk) ->ev.a;
  always @(ev.b) begin
    clkv = 1;
    #0.1 clkv = 0;
  end
  force_ce_src_if s (clkv);
  bit go;
  force_ce_a fa (na);
  force_ce_b fb (
      w,
      na,
      go
  );
  initial begin
    #0.5 s.cb.sample <= 7'h2b;
    #0.5 go = 1;
    #2 go = 0;
    #0.2 s.cb.sample <= 7'h2a;
    #0.8 go = 1;
  end
  initial begin
    #2.5;
    `checkh(w, 7'h11);
    `checkh(fa.p, 7'h2b);
    #2;
    `checkh(fa.p, 7'h2a);
  end
endmodule

// verilator lint_off MULTIDRIVEN
interface force_rr_src_if (
    input bit clk
);
  wire [6:0] d;
  assign d = 'z;
  clocking cb @(posedge clk);
    output d;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

module force_rr_f (
    input bit clk,
    input wire [6:0] p
);
  force_rr_src_if s (clk);
  initial begin
    #1 s.cb.d <= 7'h2a;
    #1.2 force p = s.d;
    #0.2 release p;
    #0.2;
    force p = s.d << 0;
    #2 release p;
  end
endmodule

module force_rr_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  force_rr_f f (
      clk,
      bus
  );
  initial begin
    #2.8;
    `checkh(bus, 7'h53);
    `checkh(f.p, 7'h2a);
  end
endmodule

// A port that stays separate, connected through a wrapper of one instance to a concatenation
// covering a net, keeps the value and enable of its connection when not forced
interface force_w1_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module force_w1_f (
    input wire [6:0] p,
    input bit clk
);
  force_w1_src_if s (clk);
  bit off;
  bit hit;
  // verilator lint_off MULTIDRIVEN
  wire [6:0] q;
  assign q = p;
  assign q = off ? 7'h00 : 'z;
  // verilator lint_on MULTIDRIVEN
  always_comb begin
    case (p)
      7'h53: hit = 1;
      default: hit = 0;
    endcase
  end
  initial begin
    #1 s.cb.sample <= 7'h2a;
    #1 force p = s.d;
    #2 release p;
  end
endmodule

module force_w1_w (
    input wire [6:0] p,
    input bit clk
);
  force_w1_f f (
      p,
      clk
  );
endmodule

module force_w1_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] a = raw;
  force_w1_w w (
      {a[6:4], a[3:0]},
      clk
  );
  initial begin
    #0.2;
    `checkh(w.f.p, 7'h53);
    `checkh(w.f.q, 7'h53);
    `checkh(w.f.hit, 1'b1);
    #2.3;
    `checkh(a, 7'h53);
    `checkh(w.f.p, 7'h2a);
    #2;
    `checkh(w.f.p, 7'h53);
    `checkh(w.f.q, 7'h53);
    `checkh(w.f.hit, 1'b1);
  end
endmodule

// A port that collapses with its connection, forced to a port of a wrapper connected to a
// concatenation covering a net, through which a port kept separate is forced, follows that net
module force_be_leaf (
    input wire [6:0] p,
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] rhs = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
  initial begin
    #1 cb.sample <= 7'h2a;
    #1 force p = rhs;
    #1 release p;
  end
endmodule

module force_be_wrapper (
    input wire [6:0] p,
    input wire [6:0] q,
    input bit clk
);
  force_be_leaf f (
      p,
      clk
  );
  initial begin
    #4 force q = p;
    #2 release q;
  end
endmodule

module force_be_top;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw_p = 7'h53, raw_q = 7'h37;
  wire [6:0] p = raw_p, q = raw_q;
  force_be_wrapper w (
      {p[6:4], p[3:0]},
      q,
      clk
  );
  initial begin
    #2.5;
    `checkh(w.f.p, 7'h2a);
    `checkh(q, 7'h37);
    #2;
    `checkh(q, 7'h53);
    `checkh(w.p, 7'h53);
    raw_p = 7'h19;
    #0.5;
    `checkh(q, 7'h19);
    `checkh(w.q, 7'h19);
  end
endmodule

// A port forced to a constant collapses with a wrapper port fed by a variable; a port forced to
// another input port collapses through two wrappers, with a port of the inner wrapper forced to a
// tristate net and read through a shift by zero
module force_cw_dut (
    input wire [7:0] data
);
  initial begin
    #2 force data = 8'h42;
    #2 release data;
  end
endmodule

// verilator lint_off MULTIDRIVEN
module force_cw_wrapper (
    input wire [7:0] data,
    output wire [7:0] observed
);
  force_cw_dut u_dut (data);
  assign observed = data;
endmodule
// verilator lint_on MULTIDRIVEN

module force_rc_observer (
    input wire [6:0] data,
    output wire match
);
  assign match = data === 7'h53;
endmodule

module force_rc_leaf (
    input wire [6:0] p,
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] rhs = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
  initial begin
    #1 cb.sample <= 7'h2a;
    #1 force p = rhs;
    #1 release p;
  end
endmodule

module force_rc_inner (
    input wire [6:0] p,
    input wire [6:0] q,
    input bit clk,
    output wire hit
);
  force_rc_leaf f (
      p,
      clk
  );
  force_rc_observer mon (
      p << 0,
      hit
  );
  initial begin
    #4 force q = p;
    #2 release q;
  end
endmodule

module force_rc_outer (
    input wire [6:0] p,
    input wire [6:0] q,
    input bit clk,
    output wire hit
);
  force_rc_inner w (
      p,
      q,
      clk,
      hit
  );
endmodule

module force_cr_top;
  logic [7:0] driver = 8'h35;
  wire [7:0] observed;
  force_cw_wrapper u_wrap (
      driver,
      observed
  );
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw_p = 7'h53, raw_q = 7'h37;
  wire [6:0] p = raw_p, q = raw_q;
  wire hit;
  force_rc_outer o (
      p,
      q,
      clk,
      hit
  );
  initial begin
    #3;
    `checkh(observed, 8'h42);
    `checkh(u_wrap.u_dut.data, 8'h42);
    #1.5;
    `checkh(q, 7'h53);
    `checkh(o.q, 7'h53);
    raw_p = 7'h19;
    #0.5;
    `checkh(q, 7'h19);
    `checkh(o.q, 7'h19);
  end
endmodule

module t (
    input tclk
);
  // Forced from nets clocking blocks drive, selected by a variable, by each mechanism of the check
  // of their writers: the forced net is high impedance where collapsing, else keeps its driver.
  // Collapsing: 0, 1, 2, 7, 16, 17, 18, 23, 30, 35, 40, 47, 48, 50, 52, 53, 56, 63, 68, 69, 71, 82, 83, 85, 86, 87, 99, 100, see force_mech_if.
  localparam bit [110:0] MECH_COLLAPSES = 111'b000000000011000000000001110110000000000101100001000000100110101100000010000100001000000100001110000000010000111;
  function automatic string mech_name(int k);
    case (k)
      0: return "selector set once";
      1: return "selector set to a parameter";
      2: return "selector set to an enumeration item";
      3: return "selector set to x, selecting the forced port";
      4: return "public selector";
      5: return "forceable selector";
      6: return "aliased selector";
      7: return "selector an initial block forces to a constant";
      8:
      return {
          "selector class code sets through a virtual interface to two ",
          "values"
      };
      9:
      return {
          "clock from a port, connected to the forced net or to the ",
          "design top"
      };
      10: return "clock from an instance output made from the forced port";
      11: return "clock gated by a function an untimed process calls";
      12: return "clock a class method writes, called from an untimed process";
      13: return "clock a process with a cycle delay writes";
      14: return "clocking block on any change of its clock";
      15: return "clocking block on an edge of a bit of a vector";
      16: return "clock from a divider";
      17: return "clock from a generator that waits before its delays";
      18:
      return {
          "clock gated by a variable a DPI export writes, called only ",
          "by initial blocks, no DPI import called"
      };
      19: return "clock made from the forced port";
      20: return "clock made from the forced port by an always_comb";
      21: return "clock gated by an enable made from the forced port";
      23: return "operand only a clocking block writes";
      24:
      return {
          "clock of a method a called method calls, from an untimed ",
          "process"
      };
      25: return "public force value";
      26: return "selector set once, but first by a process on the forced port";
      27:
      return {
          "clock a process on the forced port writes before a ",
          "conditional delay"
      };
      28:
      return {
          "clock a process on the testbench clock writes from the ",
          "forced port after a zero delay"
      };
      29: return "clocking event qualified by the forced port";
      30:
      return {
          "clock a process waiting on edges of the testbench clock ",
          "writes"
      };
      31:
      return {
          "operand a clocking block samples from the forced port within",
          " the time step"
      };
      32:
      return {
          "clock an always_comb writes that also reads the forced port,",
          " by declaration"
      };
      33:
      return {
          "clock an override writes, called through its base class from",
          " an untimed process"
      };
      34:
      return {
          "four-state selector set to zero by a process on the forced ",
          "port"
      };
      35:
      return {
          "two-state selector set to its default zero by a process on ",
          "the forced port"
      };
      36:
      return {
          "clock a process with a delay writes after waiting on the ",
          "forced port"
      };
      37:
      return {
          "clock a process with a delay writes after a task waits on ",
          "the forced port"
      };
      38:
      return {
          "clock a process with a delay writes after a task waits on an",
          " event the forced port triggers"
      };
      39:
      return {
          "clock a process with a delay writes after getting from a ",
          "mailbox the forced port fills"
      };
      40: return "clock gated by a function without side effects";
      41: return "clock gated by a function reading the forced port";
      42:
      return {
          "clock gated by a function calling a function reading the ",
          "forced port"
      };
      43:
      return {
          "clock a process on the testbench clock writes from the ",
          "forced port after a delay"
      };
      44: return "clock a class method writes, called from a final block";
      45:
      return {
          "clock a class method writes, called from the action of an ",
          "assertion"
      };
      46:
      return {
          "operand a clocking block and a continuous assignment from ",
          "the forced port write"
      };
      47:
      return {
          "clock a static variable of a class with an initializer, set ",
          "by a method an initial block calls"
      };
      48:
      return {
          "clock gated by what a constructor writes, with another ",
          "object created by an untimed process"
      };
      49:
      return {
          "clock gated by what a constructor writes, run by an ",
          "initializer of an object an untimed process creates"
      };
      50:
      return {
          "clock gated by an initialize() of a configuration from a ",
          "build phase, where an unrelated class's initialize() is ",
          "called from a process on the forced port"
      };
      51:
      return {
          "clock from a port connected to a member of a virtual ",
          "interface made from the forced port"
      };
      52:
      return {
          "clocking event on a member of a virtual interface the ",
          "testbench clock drives"
      };
      53:
      return {
          "operand a clocking block samples from the forced port before",
          " the time step"
      };
      54:
      return {
          "clock a procedural continuous assignment makes from the ",
          "forced port"
      };
      55: return "clocking output driven by a process on the forced port";
      56: return "clock gated by a function reading a variable set once";
      57: return "clock from a function incrementing a static local";
      58:
      return {
          "clock gated by what a base class initializer writes, of an ",
          "object an untimed process creates"
      };
      59:
      return {
          "clock a process with a delay writes after waiting on a ",
          "function reading the forced port"
      };
      60:
      return {
          "clock a delayed continuous assignment makes from the forced ",
          "port"
      };
      61:
      return {
          "clocking event qualified by a member of a virtual interface ",
          "made from the forced port"
      };
      62: return "clock a covergroup sampled on the forced port writes";
      63:
      return {
          "clocking output driven by a process on its clocking event, ",
          "on the testbench clock"
      };
      64:
      return {
          "clocking output driven by a process waiting on a function ",
          "reading the forced port"
      };
      65:
      return {
          "clocking output driven by a process on the clocking event ",
          "qualified by a function reading the forced port"
      };
      66:
      return {
          "clocking output driven by an always_comb reading the forced ",
          "port"
      };
      67:
      return {
          "clock an initial block forces to an expression of the forced",
          " port"
      };
      68: return "clock an initial block forces to the testbench clock";
      69:
      return {
          "clock a procedural continuous assignment makes from the ",
          "testbench clock"
      };
      70:
      return {
          "clock from a virtual function an override of which reads the",
          " forced port"
      };
      71:
      return {
          "clock gated by a random variable of a class that is never ",
          "randomized"
      };
      72:
      return {
          "clocking output driven from an interface task a process on ",
          "the forced port calls"
      };
      73: return "clock from a port connected to a function of the forced port";
      74:
      return {
          "clocking output driven by a process on a clocking block ",
          "clocked from the forced port"
      };
      75:
      return {
          "clock a process on a member of a virtual interface made from",
          " the forced port writes"
      };
      76: return "clock from an inout port made from the forced port";
      77:
      return {
          "clock an initial block forces, after a delay, from the ",
          "forced port"
      };
      78:
      return {
          "clock a process writes after a delay that may be zero, ",
          "chosen by the forced port"
      };
      79:
      return {
          "clock a process writes after a branch choosing a zero delay ",
          "by the forced port"
      };
      80:
      return {
          "clock a process writes from the forced port after a positive",
          " constant delay"
      };
      81: return "clock a force installed on edges of the forced port sets";
      82:
      return {
          "clock a derived class writes in a method that is not ",
          "virtual, called through the base class by a process on the ",
          "forced port"
      };
      83:
      return {
          "clock an override writes, where a process on the forced port",
          " calls the base method through super"
      };
      84:
      return {
          "clock from a member a process on the forced port randomizes ",
          "in an explicit list"
      };
      85:
      return {
          "clock from a member, where a process on the forced port ",
          "randomizes only another member"
      };
      86:
      return {
          "clock from a port connected to a function without side ",
          "effects of the testbench clock"
      };
      87:
      return {
          "clocking event qualified by a function without side effects ",
          "of a variable set once"
      };
      88:
      return {
          "clock a task a process on the forced port calls forces to a ",
          "constant"
      };
      89:
      return {
          "clock a process writes from the forced port after a delay of",
          " a variable"
      };
      90:
      return {
          "clock a process writes from the forced port after a delay on",
          " one branch only"
      };
      91:
      return {
          "clock a process writes from the forced port after a delay ",
          "and an event"
      };
      92:
      return {
          "clock a process writes from the forced port after a delay ",
          "and a wait"
      };
      93:
      return {
          "clock a process writes from the forced port after a delay ",
          "and a loop of events"
      };
      94:
      return {
          "clock the constructor of a base class writes, of an object a",
          " process on the forced port creates"
      };
      95:
      return {
          "clock a post_randomize of a derived class writes, randomized",
          " through the base class by a process on the forced port"
      };
      96:
      return {
          "clock a post_randomize writes, randomized from within the ",
          "class by a process on the forced port"
      };
      97:
      return {
          "clock an initial block forces to a function with side ",
          "effects of the testbench clock"
      };
      98:
      return {
          "clock from a port connected to a function with side effects ",
          "of the testbench clock"
      };
      99: return "clock gated by a variable an initial block randomizes";
      100: return "clock gated by a member a static initializer randomizes";
      101:
      return {
          "clock a process writes after a delay rounding to no time, ",
          "then a delay chosen by the forced port"
      };
      102:
      return {
          "clocking block output a process drives after a delay chosen ",
          "by the forced port"
      };
      103:
      return {
          "clock a loop after a positive delay writes while the forced ",
          "port selects"
      };
      104:
      return {
          "clock a process writes from the forced port after a delay ",
          "and a wait for its forked processes"
      };
      105:
      return {
          "clock a process writes after a delay too long for the time ",
          "precision, then a delay chosen by the forced port"
      };
      106:
      return {
          "clock an assertion's action block writes in a loop the ",
          "forced port selects, after a delay"
      };
      107:
      return {
          "clock a randcase item writes in a loop the forced port ",
          "selects, after a delay"
      };
      108:
      return {
          "clocking block output a process drives after an event ",
          "control chosen by the forced port"
      };
      109:
      return {
          "clocking block output a process on the testbench clock ",
          "drives when the forced port allows"
      };
      110:
      return {
          "clocking block output a process drives after a task waits on",
          " the forced port"
      };
      default: return "";
    endcase
  endfunction
  logic mech_clk = 1'b0;
  logic mech_go = 1'b0;
  for (genvar k = 0; k < 111; ++k) begin : g_mech
    wire [6:0] net;
    assign net = 7'h7f;
    if (k == 9) begin : g_inst
      force_mech_if #(k) m (
          .tb_clk(mech_clk),
          .ext(net[0]),
          .go(mech_go),
          .data(net)
      );
    end else if (k == 22) begin : g_inst
      force_mech_if #(k) m (
          .tb_clk(mech_clk),
          .ext(tclk),
          .go(mech_go),
          .data(net)
      );
    end else begin : g_inst
      force_mech_if #(k) m (
          .tb_clk(mech_clk),
          .ext(mech_clk),
          .go(mech_go),
          .data(net)
      );
    end
    initial begin
      #3;
      if (net !== (MECH_COLLAPSES[k] ? 7'bz : 7'h7f)) begin
        $write("%%Error: mechanism %0d, %s: got='h%x exp='h%x\n", k, mech_name(k), net,
               MECH_COLLAPSES[k] ? 7'bz : 7'h7f);
        $stop;
      end
    end
  end
  initial begin
    #1;
    mech_go = 1'b1;
    #0.5;
    mech_clk = 1'b1;
  end

  // Forced in part from the rest of the port, remaining separate
  logic pf_raw = 1'b0;
  wire [1:0] pf_net;
  assign pf_net[0] = pf_raw;
  assign pf_net[1] = ~pf_net[0];
  force_partial_child pfc (.p(pf_net));
  initial begin
    #2;
    `checkh(pf_net, 2'b10);
    `checkh(pfc.p, 2'b11);
  end

  // Forced by design code depending on the net, remaining separate
  logic [6:0] id_raw = 7'h52;
  wire [6:0] id_net;
  assign id_net = id_raw;
  force_inst_dep_src_if id_src ();
  force_inst_dep_child idc (.p(id_net));
  initial begin
    #3 id_raw = 7'h53;
    #1;
    `checkh(id_net, 7'h53);
  end

  // Forced or released in part, and forced to a value a cycle delay drives, remaining separate
  logic [6:0] rc_raw = 7'h53;
  wire [6:0] rc_net;
  assign rc_net = rc_raw;
  force_release_cat_child rcc (.p(rc_net));
  logic [6:0] fc_raw = 7'h53;
  wire [6:0] fc_net;
  assign fc_net = fc_raw;
  force_force_cat_child fcc (.p(fc_net));
  force_cycle_drv_top cdt ();
  force_conn_rel_top crt ();
  force_conn_slice_top cst ();
  force_conn_chain_top cct ();
  force_conn_peer_top cpt ();
  force_conn_timed_top ctt ();
  force_conn_sib_top cbt ();
  force_conn_sdecl_top cdt2 ();
  force_cat_top ccat ();
  force_pm_top cpm ();
  force_nest_top cnest ();
  force_sl_top csl ();
  force_bh_top cbh ();
  force_rw_top crw ();
  force_ep_top cep ();
  force_fold_top cfold ();
  force_lc_top clc ();
  force_ur_top cur ();
  force_cd_top ccd ();
  force_pc_top cpc ();
  force_iu_top ciu ();
  force_cm_top ccm ();
  force_dp_top cdp ();
  force_ce_top cce ();
  force_rr_top crr ();
  force_w1_top cw1 ();
  force_be_top cbe ();
  force_cr_top ccr ();
  initial begin
    #1 rc_raw = 7'h51;
    fc_raw = 7'h51;
    #2;
    `checkh(fc_net, 7'h51);
    `checkh(rc_net, 7'h51);
    `checkh(rcc.p, 7'h54);
    `checkh(cdt.bus, 7'h52);
  end

  initial begin
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
