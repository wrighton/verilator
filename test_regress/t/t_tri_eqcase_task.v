// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Case equality in a function or a task compares high impedance as elsewhere

module sub (
    inout wire [6:0] p
);
endmodule

// An input port not read in its module
module lin (
    input wire [2:0] i
);
endmodule

module lin32 (
    input bit [31:0] i
);
endmodule

// Compares its own port in a function, called from another module
module port_fn (
    input wire [3:0] p
);
  function automatic bit pz();
    return p === 4'bzzzz;
  endfunction
endmodule

module t;
  logic en = 1'b0;
  wire [6:0] n = en ? 7'h35 : 7'bzzzzzzz;
  sub u (n);
  wire [3:0] pv = 4'b0011;
  port_fn u_pf (pv);
  // A port of another instance compares as its connection drives it
  logic [2:0] lvar = 3'b010;
  wire [2:0] lw = lvar;
  lin u_lin (lw);
  lin u_lin_nc (.i());
  byte q[$] = '{8'h01, 8'h02, 8'h03, 8'h04};
  lin32 u_lin_q (.i({>>{q}}));
  function automatic bit p1_is_z();
    return u.p[1] === 1'bz;
  endfunction

  // A variable holds no z
  logic [6:0] var_v = 7'h35;
  function automatic bit var_is_z();
    return var_v === 7'bzzzzzzz;
  endfunction
  function automatic bit arg_is_z(input logic [6:0] arg);
    logic [6:0] lcl;
    lcl = arg;
    return lcl === 7'bzzzzzzz || arg === 7'bzzzzzzz;
  endfunction
  function automatic bit late_is_z();
    bit res;
    res = 1'b0;
    res = n === 7'bzzzzzzz;
    return res;
  endfunction
  function automatic bit nested_not_both_z();
    return {n === 7'bzzzzzzz, n[0] === 1'bz} !== 2'b11;
  endfunction
  function automatic bit n_is_z();
    return n === 7'bzzzzzzz;
  endfunction
  function bit p_is_driven();
    return u.p !== 7'bzzzzzzz;
  endfunction
  bit task_is_z;
  task check_static;
    task_is_z = n[2] === 1'bz;
  endtask
  task automatic check_automatic(output bit is_z);
    is_z = u.p[6:4] === 3'bzzz;
  endtask

  initial begin
    bit is_z;
    #1;
    `checkh(u_pf.pz(), 1'b0);
    `checkh(var_is_z(), 1'b0);
    `checkh(arg_is_z(var_v), 1'b0);
    `checkh(n_is_z(), 1'b1);
    `checkh(nested_not_both_z(), 1'b0);
    `checkh(late_is_z(), 1'b1);
    `checkh(p_is_driven(), 1'b0);
    `checkh(p1_is_z(), 1'b1);
    `checkh(u.p[1] === 1'bz, 1'b1);
    `checkh(u_lin.i === 3'bzzz, 1'b0);
    `checkh(u_lin.i[0] === 1'bz, 1'b0);
    `checkh(u_lin_nc.i === 3'bzzz, 1'b1);
    `checkh(u_lin_q.i === 32'h01020304, 1'b1);
    check_static();
    `checkh(task_is_z, 1'b1);
    check_automatic(is_z);
    `checkh(is_z, 1'b1);
    en = 1'b1;
    #1;
    `checkh(n_is_z(), 1'b0);
    `checkh(nested_not_both_z(), 1'b1);
    `checkh(late_is_z(), 1'b0);
    `checkh(p_is_driven(), 1'b1);
    `checkh(p1_is_z(), 1'b0);
    `checkh(u.p[1] === 1'bz, 1'b0);
    check_static();
    `checkh(task_is_z, 1'b0);
    check_automatic(is_z);
    `checkh(is_z, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
