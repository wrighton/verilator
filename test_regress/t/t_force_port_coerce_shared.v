// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Input net ports of interfaces bound into a module, written through clocking blocks and
// sharing the net they are connected to, which holds the last write of any of them: a force of
// the net is seen through each, and its release gives the net and the ports the last write, also
// one made while forced

interface ifc (
    input logic clk,
    input logic vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface

interface ifc4 (
    input logic clk,
    input logic [3:0] vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface

module dut (
    input logic clk,
    input logic req,
    output logic resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

module dut4 (
    input logic clk,
    input logic [3:0] req,
    output logic [3:0] resp
);
  always_ff @(posedge clk) resp <= req;
endmodule

interface harness_a;
  ifc i (
      .clk(dut.clk),
      .vld(dut.req)
  );
endinterface

interface harness_b;
  ifc i (
      .clk(dut.clk),
      .vld(dut.req)
  );
endinterface

interface harness4_a;
  ifc4 i (
      .clk(dut4.clk),
      .vld(dut4.req)
  );
endinterface

interface harness4_b;
  ifc4 i (
      .clk(dut4.clk),
      .vld(dut4.req)
  );
endinterface

// On bit 2 only
interface harness4_c;
  ifc i (
      .clk(dut4.clk),
      .vld(dut4.req[2])
  );
endinterface

interface harness4_d;
  ifc i (
      .clk(dut4.clk),
      .vld(dut4.req[2])
  );
endinterface

// Read through a virtual interface, so kept as not shared: forced, it is seen, but a release
// keeps the forced value
interface ifcv (
    input logic clk,
    input logic vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface

module dutv (
    input logic clk,
    input logic req
);
endmodule

interface harnessv_a;
  ifcv i (
      .clk(dutv.clk),
      .vld(dutv.req)
  );
endinterface

interface harnessv_b;
  ifcv i (
      .clk(dutv.clk),
      .vld(dutv.req)
  );
endinterface

// An element of an array, so kept as not shared too
module duta (
    input logic clk,
    input logic req[2]
);
endmodule

interface harnessa_a;
  ifc i (
      .clk(duta.clk),
      .vld(duta.req[1])
  );
endinterface

interface harnessa_b;
  ifc i (
      .clk(duta.clk),
      .vld(duta.req[1])
  );
endinterface

// Wider nets: whole 80-bit ports, and 40-bit ports on bits of a 64-bit net
interface ifcw (
    input logic clk,
    input logic [79:0] vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface

// The connections of ports on bits of a net still warn as a loop, though the net's own
// warnings are off
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off UNOPTFLAT */
interface ifcq (
    input logic clk,
    input logic [39:0] vld
);
  clocking cb @(posedge clk);
    output vld;
  endclocking
endinterface
/* verilator lint_on UNOPTFLAT */
/* verilator lint_on MULTIDRIVEN */

module dutw (
    input logic clk,
    input logic [79:0] req
);
endmodule

module dutq (
    input logic clk,
    input logic [63:0] req
);
endmodule

interface harnessw_a;
  ifcw i (
      .clk(dutw.clk),
      .vld(dutw.req)
  );
endinterface

interface harnessw_b;
  ifcw i (
      .clk(dutw.clk),
      .vld(dutw.req)
  );
endinterface

interface harnessq_a;
  ifcq i (
      .clk(dutq.clk),
      .vld(dutq.req[55:16])
  );
endinterface

interface harnessq_b;
  ifcq i (
      .clk(dutq.clk),
      .vld(dutq.req[55:16])
  );
endinterface

bind dutw harnessw_a ha ();
bind dutw harnessw_b hb ();
bind dutq harnessq_a ha ();
bind dutq harnessq_b hb ();
bind dutv harnessv_a ha ();
bind dutv harnessv_b hb ();
bind duta harnessa_a ha ();
bind duta harnessa_b hb ();
bind dut harness_a ha ();
bind dut harness_b hb ();
bind dut4 harness4_a ha ();
bind dut4 harness4_b hb ();
bind dut4 harness4_c hc ();
bind dut4 harness4_d hd ();

// Forces a bit of a net of another module
module other;
  initial begin
    #17 force t.w.req[3] = 1'b0;
    #10 release t.w.req[3];
  end
endmodule

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  // Two instances, the first forced: a force of a constant, of a variable and of a function
  dut d0 (
      .clk(clk),
      .req(),
      .resp()
  );
  dut d1 (
      .clk(clk),
      .req(),
      .resp()
  );
  dut d2 (
      .clk(clk),
      .req(),
      .resp()
  );
  // Bits of a wider net, forced in this module and in another
  dut4 w (
      .clk(clk),
      .req(),
      .resp()
  );
  other o ();
  dutv dv (
      .clk(clk),
      .req()
  );
  duta da (
      .clk(clk),
      .req()
  );
  virtual ifcv vif;
  dutw ww (
      .clk(clk),
      .req()
  );
  dutq wq (
      .clk(clk),
      .req()
  );

  // Wider nets
  initial begin
    @(ww.ha.i.cb);
    ww.ha.i.cb.vld <= 80'h1234_5678_9abc_def0_1234;
    wq.ha.i.cb.vld <= 40'h12_3456_789a;
    #1;
    force ww.req[71:8] = '0;
    force wq.req[47:24] = '1;
    #1;
    `checkh({ww.req, ww.ha.i.vld, ww.hb.i.vld}, {3{80'h1200_0000_0000_0000_0034}});
    `checkh({wq.ha.i.vld, wq.hb.i.vld}, {2{40'h12_ffff_ff9a}});
    @(ww.hb.i.cb);
    ww.hb.i.cb.vld <= 80'h0;
    wq.hb.i.cb.vld <= 40'h0;
    #1;
    release ww.req[71:8];
    release wq.req[47:24];
    `checkh({ww.req, ww.ha.i.vld, ww.hb.i.vld}, {3{80'h0}});
    `checkh({wq.req[55:16], wq.ha.i.vld, wq.hb.i.vld}, {3{40'h0}});
  end

  logic v = 1'b0;
  int calls = 0;
  function automatic logic pick(input logic x);
    ++calls;
    return x;
  endfunction

  initial begin
    @(d0.ha.i.cb);
    d0.ha.i.cb.vld <= 1'b1;
    d1.ha.i.cb.vld <= 1'b1;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld, d1.req, d1.ha.i.vld, d1.hb.i.vld}, 6'b111_111);
    // Released, the net and the ports take the last write
    @(d0.hb.i.cb);
    d0.hb.i.cb.vld <= 1'b0;
    #1;
    force d0.req = 1'b1;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld, d1.req}, 4'b111_1);
    release d0.req;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b000);
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld, d0.resp}, 4'b000_1);
    // A write while forced is the last write, which the release gives; the other instance is
    // written and not forced
    force d0.req = 1'b0;
    @(d0.hb.i.cb);
    d0.hb.i.cb.vld <= 1'b1;
    d1.hb.i.cb.vld <= 1'b0;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld, d1.req, d1.ha.i.vld, d1.hb.i.vld}, 6'b000_000);
    `checkh(d0.resp, 1'b0);
    release d0.req;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b111);
    // A force of a variable, which it follows, and of a function, called once
    force d0.req = v;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b000);
    v = 1'b1;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b111);
    force d0.req = pick(1'b0);
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b000);
    release d0.req;
    #1;
    `checkh({d0.req, d0.ha.i.vld, d0.hb.i.vld}, 3'b111);
    `checkh(calls, 1);
  end

  // Kept as not shared, forced
  initial begin
    vif = dv.ha.i;
    @(dv.ha.i.cb);
    dv.ha.i.cb.vld <= 1'b0;
    da.ha.i.cb.vld <= 1'b0;
    #1;
    force dv.req = 1'b1;
    force da.req[1] = 1'b1;
    #1;
    `checkh({dv.req, vif.vld, dv.hb.i.vld}, 3'b111);
    `checkh({da.req[1], da.ha.i.vld, da.hb.i.vld}, 3'b111);
    release dv.req;
    release da.req[1];
  end

  // A port forced itself keeps its own force
  initial begin
    @(d2.ha.i.cb);
    d2.ha.i.cb.vld <= 1'b1;
    #1;
    force d2.req = 1'b0;
    force d2.ha.i.vld = 1'b1;
    #1;
    `checkh({d2.req, d2.ha.i.vld, d2.hb.i.vld}, 3'b010);
    release d2.ha.i.vld;
    release d2.req;
    #1;
    `checkh({d2.req, d2.ha.i.vld, d2.hb.i.vld}, 3'b111);
  end

  initial begin
    @(w.ha.i.cb);
    w.ha.i.cb.vld <= 4'b1010;
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b1010}});
    `checkh({w.hc.i.vld, w.hd.i.vld}, 2'b00);
    force w.req[0] = 1'b1;
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b1011}});
    @(w.hb.i.cb);
    w.hb.i.cb.vld <= 4'b1100;
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b1101}});
    `checkh({w.hc.i.vld, w.hd.i.vld}, 2'b11);
    // Forced from the other module at 17
    #2;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b0101}});
    release w.req[0];
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b0100}});
    // Released by the other module at 27
    #10;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b1100}});
    // Through the ports on bit 2
    @(w.hc.i.cb);
    w.hc.i.cb.vld <= 1'b0;
    #1;
    `checkh({w.req, w.hc.i.vld, w.hd.i.vld}, {4'b1000, 2'b00});
    force w.req[2] = 1'b1;
    #1;
    `checkh({w.req, w.ha.i.vld, w.hc.i.vld, w.hd.i.vld}, {4'b1100, 4'b1100, 2'b11});
    @(w.hd.i.cb);
    w.hd.i.cb.vld <= 1'b1;
    #1;
    release w.req[2];
    `checkh({w.req, w.ha.i.vld, w.hc.i.vld, w.hd.i.vld}, {4'b1100, 4'b1100, 2'b11});
    @(w.hc.i.cb);
    w.hc.i.cb.vld <= 1'b0;
    #1;
    `checkh({w.req, w.hc.i.vld, w.hd.i.vld}, {4'b1000, 2'b00});
    // A port written while a bit of the net is forced
    force w.req[0] = 1'b1;
    @(w.ha.i.cb);
    w.ha.i.cb.vld <= 4'b0110;
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b0111}});
    release w.req[0];
    #1;
    `checkh({w.req, w.ha.i.vld, w.hb.i.vld}, {3{4'b0110}});
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
