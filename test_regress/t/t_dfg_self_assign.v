// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Processes that use the value they left in a variable, so it keeps it

// verilator lint_off UNOPTFLAT

module patcher #(
    parameter bit EN = 0
) (
    input logic [7:0] d,
    output logic [7:0] q
);
  // Does nothing if not enabled
  function automatic void patch(inout logic [7:0] o);
    if (EN) o = d;
  endfunction
  logic [7:0] value = 8'h11;
  always @* patch(value);
  assign q = value;
endmodule

module t;
  function automatic void nothing(inout logic [1:0] o);
  endfunction

  logic [7:0] d = 8'h5;
  logic [7:0] q_off;
  logic [7:0] q_on;
  patcher #(0) u_off (
      .d(d),
      .q(q_off)
  );
  patcher #(1) u_on (
      .d(d),
      .q(q_on)
  );

  // The whole process
  logic [1:0] called = 2'h1;
  always @* nothing(called);
  logic [1:0] copied = 2'h2;
  logic [1:0] copy;
  always @* begin
    copy = copied;
    copied = copy;
  end
  // Some bits, and an element of an array
  function automatic void nothing_wide(inout logic [7:0] o);
  endfunction
  logic [7:0] part = 8'ha5;
  always @* nothing(part[5:4]);
  logic [7:0] array[2] = '{8'h11, 8'h22};
  always @* nothing_wide(array[1]);
  // Only after simplification
  logic [7:0] same = 8'h33;
  always @* begin
    if (d[0]) same = same | same;
    else same = same;
  end

  // Expressions of its own value
  logic set = 1'b0;
  logic [7:0] sticky = 8'h31;
  always @* sticky[4:1] = sticky[4:1] | (sticky[4:1] & {4{set}});
  // verilator lint_off ALWCOMBORDER
  // verilator lint_off MULTIDRIVEN
  logic [7:0] sticky_comb = 8'h31;
  always_comb sticky_comb[4:1] = sticky_comb[4:1] | (d[7:4] & {4{set}});
  // verilator lint_on MULTIDRIVEN
  // verilator lint_on ALWCOMBORDER

  initial begin
    #1;
    `checkh(q_off, 8'h11);
    `checkh(q_on, 8'h5);
    `checkh(called, 2'h1);
    `checkh(copied, 2'h2);
    `checkh(part, 8'ha5);
    `checkh(array[1], 8'h22);
    `checkh(same, 8'h33);
    `checkh(sticky, 8'h31);
    `checkh(sticky_comb, 8'h31);
    d = 8'h6;
    called = 2'h2;
    copied = 2'h3;
    part = 8'hba;
    array[1] = 8'h23;
    same = 8'h44;
    #1;
    `checkh(q_off, 8'h11);
    `checkh(q_on, 8'h6);
    `checkh(called, 2'h2);
    `checkh(copied, 2'h3);
    `checkh(part, 8'hba);
    `checkh(array[1], 8'h23);
    `checkh(same, 8'h44);
    d = 8'h36;
    set = 1'b1;
    #1;
    `checkh(sticky, 8'h31);
    `checkh(sticky_comb, 8'h37);
    d = 8'h6;
    #1;
    `checkh(sticky_comb, 8'h37);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
