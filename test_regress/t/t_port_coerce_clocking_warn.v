// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A clocking block output driving an input net port of its interface, where the port is not
// coerced to inout, which ASSIGNIN is then told of (IEEE 1800-2023 23.3.3.1), and drivers of
// coerced ports whose values depend on strengths, which it is also told of

interface ifc_const (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_narrow (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var_written (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_var_two (
    input logic clk,
    input logic [7:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

// A driver of a strength, a gate on a port declared without a net type
module str_kind (
    pad,
    seen
);
  input pad;
  output seen;
  buf (weak0, weak1) p0 (pad, 1'b1);
  assign seen = pad;
endmodule

// A driver of a strength on a port declared as a wire, connected to a select
module str_sel (
    input wire pad,
    output seen
);
  buf (weak0, weak1) p0 (pad, 1'b1);
  assign seen = pad;
endmodule

// Two drivers of a strength
module two_weak (
    pad,
    seen
);
  input pad;
  output seen;
  buf (weak0, weak1) p0 (pad, 1'b1);
  buf (weak0, weak1) p1 (pad, 1'b1);
  assign seen = pad;
endmodule

// An output port connection of an instance with a driver of a strength inside
module weak_out (
    output o
);
  assign (weak0, weak1) o = 1'b1;
endmodule
module mid (
    input wire pad,
    output seen
);
  weak_out w (.o(pad));
  assign seen = pad;
endmodule

module t (
    input logic clk,
    input logic [7:0] top_data
);
  // Test: a top-level port
  clocking cb @(posedge clk);
    output top_data;
  endclocking

  // Test: a constant
  ifc_const u_const (
      .clk(clk),
      .data(8'h00)
  );
  // Test: a narrower net, needing extension
  // verilator lint_off WIDTHEXPAND
  wire [3:0] n_narrow;
  ifc_narrow u_narrow (
      .clk(clk),
      .data(n_narrow)
  );
  // verilator lint_on WIDTHEXPAND
  // Test: a variable
  logic [7:0] v_var;
  ifc_var u_var (
      .clk(clk),
      .data(v_var)
  );
  // Test: a variable written elsewhere
  logic [7:0] v_written;
  ifc_var_written u_var_written (
      .clk(clk),
      .data(v_written)
  );
  initial v_written = 8'h22;
  // Test: a variable two interfaces connect to
  logic [7:0] v_two;
  ifc_var_two u_var_two_a (
      .clk(clk),
      .data(v_two)
  );
  ifc_var_two u_var_two_b (
      .clk(clk),
      .data(v_two)
  );

  // Test: drivers of a strength, and an output port connection, of coerced ports, whose values
  // depend on strengths across ports
  logic d = 1'b0;
  wire p_kind, s_kind, s_sel, p_two, s_two, p_mid, s_mid;
  wire [1:0] n_sel;
  assign p_kind = d;
  assign n_sel = {d, d};
  assign p_two = d;
  assign p_mid = d;
  str_kind u_kind (
      .pad(p_kind),
      .seen(s_kind)
  );
  str_sel u_sel (
      .pad(n_sel[1]),
      .seen(s_sel)
  );
  two_weak u_two (
      .pad(p_two),
      .seen(s_two)
  );
  mid u_mid (
      .pad(p_mid),
      .seen(s_mid)
  );
endmodule
