// DESCRIPTION: Verilator: Tristate assignments within one procedural block
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

interface tri_proc_if;
  logic [6:0] whole_result;
  logic [3:0] partial_result;
endinterface

// A port driven here, and by a pull in the parent, read here after its assignment, also with a
// variable of the module in the same process
module own_port (
    input clk,
    output logic [3:0] p,
    input int cyc
);
  logic [3:0] local_result;
  always @(posedge clk) begin
    if (cyc != 0) `checkh(p, 4'bzz11);
    p = 4'bzz11;
    local_result = 4'b1z1z;
    `checkh(p, 4'bzz11);
    `checkh(local_result, 4'b1z1z);
  end
endmodule

module t (
    input clk,
    output logic [3:0] top_out
);

  int cyc = 0;
  logic [5:0] select = '0;
  logic [6:0] result;
  logic enable_a = 1'b0;
  logic enable_b = 1'b0;
  logic enable_lo = 1'b0;
  logic enable_hi = 1'b0;
  logic clear_lo = 1'b0;
  logic [1:0] index = 2'd0;
  logic [3:0] partial_result;
  logic [3:0] concat_result;
  logic [3:0] indexed_result;
  tri_proc_if proc_if ();
  // verilator lint_off MULTIDRIVEN
  logic [6:0] multi_result;
  // verilator lint_on MULTIDRIVEN

  always_comb begin
    result = 'z;
    case (select)
      6'h2a: result = 7'h55;
      6'h2b: result = 7'h00;
      6'h2c: result = 7'bzz_00010;
      default: ;
    endcase
  end

  always_comb begin
    multi_result = 'z;
    if (enable_a) multi_result = 7'h01;
  end

  always_comb begin
    multi_result = 'z;
    if (enable_b) multi_result = 7'h04;
  end

  always_comb begin
    partial_result = 'z;
    if (enable_lo) partial_result[1:0] = 2'b01;
    if (enable_hi) partial_result[3:2] = 2'b10;
    if (clear_lo) partial_result[0] = 1'b0;
  end

  always_comb begin
    concat_result = 'z;
    if (enable_lo) {concat_result[3], concat_result[0]} = 2'b10;
  end

  always_comb begin
    indexed_result = 'z;
    if (enable_lo) indexed_result[index] = 1'b1;
  end

  always_comb begin
    proc_if.whole_result = 'z;
    if (enable_a) proc_if.whole_result = 7'h21;
  end

  always_comb begin
    proc_if.partial_result = 'z;
    if (enable_lo) proc_if.partial_result[2:1] = 2'b10;
  end

  wire [3:0] port_net;
  pullup (port_net[3]);
  own_port u_own_port (
      .clk,
      .p(port_net),
      .cyc
  );

  // A reference argument of a task is the variable itself; a block naming the variable also
  // hierarchically reads it the same way by either name
  task automatic own_read(const ref logic [3:0] a, output logic [3:0] o);
    o = a;
  endtask
  logic [3:0] arg_result;
  logic [3:0] arg_copy;
  logic [3:0] xref_result;
  always @(posedge clk) begin
    arg_result = 4'bzz01;
    own_read(arg_result, arg_copy);
    // The argument is the variable itself, whose known bits a copy keeps
    if (cyc != 0) `checkh(arg_copy[1:0], 2'b01);
    xref_result = cyc[0] ? 4'bz001 : 4'b0010;
    `checkh(xref_result[1:0], t.xref_result[1:0]);
  end

  // Reads in a later assignment to the variable read the value assigned before it, also as
  // seen through a net
  logic [3:0] rot_result;
  wire [3:0] rot_net = rot_result;
  logic [3:0] sel_result;
  always @(posedge clk) begin
    if (cyc[0]) rot_result = 4'b10z1;
    else rot_result = 4'b0z01;
    rot_result = {rot_result[2:0], rot_result[3]};
    if (cyc[0]) begin
      `checkh(rot_result, 4'b0z11);
    end
    else begin
      `checkh(rot_result, 4'bz010);
    end
    sel_result = 4'b1z0z;
    sel_result = cyc[0] ? sel_result : 4'bzzzz;
    if (cyc[0]) begin
      `checkh(sel_result, 4'b1z0z);
    end
    else begin
      `checkh(sel_result, 4'bzzzz);
    end
  end
  always @(negedge clk) begin
    if (cyc[0]) begin
      `checkh(rot_net, 4'bz010);
    end
    else if (cyc != 0) begin
      `checkh(rot_net, 4'b0z11);
    end
  end

  // A top-level output port read after its assignment
  always @(posedge clk) begin
    top_out = 4'bz10z;
    `checkh(top_out, 4'bz10z);
  end

  // Reads after the block's own assignment, also of a casez, read the value it assigned
  logic [3:0] own_result;
  logic own_match;
  always @(posedge clk) begin
    if (cyc[0]) begin
      own_result = 4'b10z1;
      `checkh(own_result, 4'b10z1);
    end
    else begin
      own_result = 4'(cyc);
      `checkh(own_result, 4'(cyc));
    end
    casez (own_result)
      4'b?001: own_match = 1'b1;
      default: own_match = 1'b0;
    endcase
    `checkh(own_match, cyc[0]);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      select <= 6'h2a;
      enable_a <= 1'b1;
      enable_lo <= 1'b1;
      enable_hi <= 1'b1;
    end
    else if (cyc == 1) begin
      `checkh(result, 7'h55);
      `checkh(multi_result, 7'h01);
      `checkh(partial_result, 4'b1001);
      `checkh(concat_result, 4'b1zz0);
      `checkh(indexed_result, 4'bzzz1);
      `checkh(proc_if.whole_result, 7'h21);
      `checkh(proc_if.partial_result, 4'bz10z);
      select <= 6'h2b;
      enable_a <= 1'b0;
      enable_b <= 1'b1;
      clear_lo <= 1'b1;
      index <= 2'd2;
    end
    else if (cyc == 2) begin
      `checkh(result, 7'h00);
      `checkh(multi_result, 7'h04);
      `checkh(partial_result, 4'b1000);
      `checkh(concat_result, 4'b1zz0);
      `checkh(indexed_result, 4'bz1zz);
      `checkh(proc_if.whole_result, 7'hzz);
      `checkh(proc_if.partial_result, 4'bz10z);
      select <= 6'h2c;
      enable_b <= 1'b0;
      enable_hi <= 1'b0;
      clear_lo <= 1'b0;
    end
    else if (cyc == 3) begin
      `checkh(result, 7'bzz_00010);
      `checkh(multi_result, 7'hzz);
      `checkh(partial_result, 4'bzz01);
      `checkh(concat_result, 4'b1zz0);
      `checkh(indexed_result, 4'bz1zz);
      `checkh(proc_if.whole_result, 7'hzz);
      `checkh(proc_if.partial_result, 4'bz10z);
      select <= 6'h00;
      enable_lo <= 1'b0;
    end
    else if (cyc == 4) begin
      `checkh(result, 7'hzz);
      `checkh(partial_result, 4'bzzzz);
      `checkh(concat_result, 4'bzzzz);
      `checkh(indexed_result, 4'bzzzz);
      `checkh(proc_if.whole_result, 7'hzz);
      `checkh(proc_if.partial_result, 4'bzzzz);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
