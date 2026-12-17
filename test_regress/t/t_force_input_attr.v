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

// An input port under a wrapper of one instance, forced to a variable or a tristate net a clocking
// block drives, whose wrapper port connects to a net or variable that is public, forceable, or
// driven through a hierarchical reference: outside the force, the port keeps the value and enable
// of its connection, seen by case equality, a case statement and a tristate reader

interface pub_var_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module pub_var_f (
    input wire [6:0] p,
    input bit clk
);
  pub_var_src_if s (clk);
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
    #1 force p = s.sample;
    #2 release p;
  end
endmodule

module pub_var_w (
    input wire [6:0] p,
    input bit clk
);
  pub_var_f f (
      p,
      clk
  );
endmodule

interface pub_net_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module pub_net_f (
    input wire [6:0] p,
    input bit clk
);
  pub_net_src_if s (clk);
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

module pub_net_w (
    input wire [6:0] p,
    input bit clk
);
  pub_net_f f (
      p,
      clk
  );
endmodule

interface frc_var_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module frc_var_f (
    input wire [6:0] p,
    input bit clk
);
  frc_var_src_if s (clk);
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
    #1 force p = s.sample;
    #2 release p;
  end
endmodule

module frc_var_w (
    input wire [6:0] p,
    input bit clk
);
  frc_var_f f (
      p,
      clk
  );
endmodule

interface frc_net_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module frc_net_f (
    input wire [6:0] p,
    input bit clk
);
  frc_net_src_if s (clk);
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

module frc_net_w (
    input wire [6:0] p,
    input bit clk
);
  frc_net_f f (
      p,
      clk
  );
endmodule

interface xref_var_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module xref_var_f (
    input wire [6:0] p,
    input bit clk
);
  xref_var_src_if s (clk);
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
    #1 force p = s.sample;
    #2 release p;
  end
endmodule

module xref_var_w (
    input wire [6:0] p,
    input bit clk
);
  xref_var_f f (
      p,
      clk
  );
endmodule

interface xref_net_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module xref_net_f (
    input wire [6:0] p,
    input bit clk
);
  xref_net_src_if s (clk);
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

module xref_net_w (
    input wire [6:0] p,
    input bit clk
);
  xref_net_f f (
      p,
      clk
  );
endmodule

interface pubv_var_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module pubv_var_f (
    input wire [6:0] p,
    input bit clk
);
  pubv_var_src_if s (clk);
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
    #1 force p = s.sample;
    #2 release p;
  end
endmodule

module pubv_var_w (
    input wire [6:0] p,
    input bit clk
);
  pubv_var_f f (
      p,
      clk
  );
endmodule

interface pubv_net_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module pubv_net_f (
    input wire [6:0] p,
    input bit clk
);
  pubv_net_src_if s (clk);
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

module pubv_net_w (
    input wire [6:0] p,
    input bit clk
);
  pubv_net_f f (
      p,
      clk
  );
endmodule

module force_attr_drv;
  assign t.a_xref_var = t.raw;
  assign t.a_xref_net = t.raw;
endmodule

module t;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] a_pub_var  /*verilator public*/ = raw;
  wire [6:0] a_pub_net  /*verilator public*/ = raw;
  wire [6:0] a_frc_var  /*verilator forceable*/ = raw;
  wire [6:0] a_frc_net  /*verilator forceable*/ = raw;
  wire [6:0] a_xref_var;
  wire [6:0] a_xref_net;
  // A public variable, not a net, of the wrapper's connection
  logic [6:0] a_pubv_var  /*verilator public_flat_rw*/;
  logic [6:0] a_pubv_net  /*verilator public_flat_rw*/;
  always_comb a_pubv_var = raw;
  always_comb a_pubv_net = raw;
  force_attr_drv d ();
  pub_var_w w_pub_var (
      a_pub_var,
      clk
  );
  pub_net_w w_pub_net (
      a_pub_net,
      clk
  );
  frc_var_w w_frc_var (
      a_frc_var,
      clk
  );
  frc_net_w w_frc_net (
      a_frc_net,
      clk
  );
  xref_var_w w_xref_var (
      a_xref_var,
      clk
  );
  xref_net_w w_xref_net (
      a_xref_net,
      clk
  );
  pubv_var_w w_pubv_var (
      a_pubv_var,
      clk
  );
  pubv_net_w w_pubv_net (
      a_pubv_net,
      clk
  );
  initial begin
    #0.2;
    `checkh(w_pub_var.f.p, 7'h53);
    `checkh(w_pub_var.f.hit, 1'b1);
    `checkh(w_pub_var.f.q, 7'h53);
    `checkh(w_pub_net.f.p, 7'h53);
    `checkh(w_pub_net.f.hit, 1'b1);
    `checkh(w_pub_net.f.q, 7'h53);
    `checkh(w_frc_var.f.p, 7'h53);
    `checkh(w_frc_var.f.hit, 1'b1);
    `checkh(w_frc_var.f.q, 7'h53);
    `checkh(w_frc_net.f.p, 7'h53);
    `checkh(w_frc_net.f.hit, 1'b1);
    `checkh(w_frc_net.f.q, 7'h53);
    `checkh(w_xref_var.f.p, 7'h53);
    `checkh(w_xref_var.f.hit, 1'b1);
    `checkh(w_xref_var.f.q, 7'h53);
    `checkh(w_xref_net.f.p, 7'h53);
    `checkh(w_xref_net.f.hit, 1'b1);
    `checkh(w_xref_net.f.q, 7'h53);
    `checkh(w_pubv_var.f.p, 7'h53);
    `checkh(w_pubv_var.f.hit, 1'b1);
    `checkh(w_pubv_var.f.q, 7'h53);
    `checkh(w_pubv_net.f.p, 7'h53);
    `checkh(w_pubv_net.f.hit, 1'b1);
    `checkh(w_pubv_net.f.q, 7'h53);
    #2.3;
    `checkh(w_pub_var.f.p, 7'h2a);
    `checkh(w_pub_net.f.p, 7'h2a);
    `checkh(w_frc_var.f.p, 7'h2a);
    `checkh(w_frc_net.f.p, 7'h2a);
    `checkh(w_xref_var.f.p, 7'h2a);
    `checkh(w_xref_net.f.p, 7'h2a);
    `checkh(w_pubv_var.f.p, 7'h2a);
    `checkh(w_pubv_net.f.p, 7'h2a);
    #2;
    `checkh(w_pub_var.f.p, 7'h53);
    `checkh(w_pub_var.f.hit, 1'b1);
    `checkh(w_pub_var.f.q, 7'h53);
    `checkh(w_pub_net.f.p, 7'h53);
    `checkh(w_pub_net.f.hit, 1'b1);
    `checkh(w_pub_net.f.q, 7'h53);
    `checkh(w_frc_var.f.p, 7'h53);
    `checkh(w_frc_var.f.hit, 1'b1);
    `checkh(w_frc_var.f.q, 7'h53);
    `checkh(w_frc_net.f.p, 7'h53);
    `checkh(w_frc_net.f.hit, 1'b1);
    `checkh(w_frc_net.f.q, 7'h53);
    `checkh(w_xref_var.f.p, 7'h53);
    `checkh(w_xref_var.f.hit, 1'b1);
    `checkh(w_xref_var.f.q, 7'h53);
    `checkh(w_xref_net.f.p, 7'h53);
    `checkh(w_xref_net.f.hit, 1'b1);
    `checkh(w_xref_net.f.q, 7'h53);
    `checkh(w_pubv_var.f.p, 7'h53);
    `checkh(w_pubv_var.f.hit, 1'b1);
    `checkh(w_pubv_var.f.q, 7'h53);
    `checkh(w_pubv_net.f.p, 7'h53);
    `checkh(w_pubv_net.f.hit, 1'b1);
    `checkh(w_pubv_net.f.q, 7'h53);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
