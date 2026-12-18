// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, '===' and '!==' of two values that are not constants
// compare z bits too: z matches only z (IEEE 1800-2023 11.4.5)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc (
    inout wire [3:0] p
);
  function automatic bit same(input logic [3:0] value);
    return p === value;
  endfunction
endinterface

module reader (
    ifc x
);
  wire [3:0] y;
  assign y = x.p;
endmodule

module t;
  wire [3:0] n;
  wire [3:0] m;
  wire [3:0] undriven;
  logic n_oe = 1;
  logic m_oe = 0;
  logic [3:0] data = 4'h0;
  logic [3:0] expected = 4'h0;
  logic result;
  int picked;

  ifc i (.p(n));
  ifc j (.p(m));
  ifc k (.p(undriven));
  reader r (.x(k));

  assign n = n_oe ? data : 'z;
  assign m = m_oe ? data : 'z;

  task check(logic n_z, logic m_z);
    // The value of a z bit is 0 here, as is the data
    result = n === expected;
    `checkd(result, !n_z);
    result = expected !== n;
    `checkd(result, n_z);
    result = i.p === expected;
    `checkd(result, !n_z);
    result = i.same(expected);
    `checkd(result, !n_z);
    result = n === m;
    `checkd(result, n_z == m_z);
    result = i.p !== j.p;
    `checkd(result, n_z != m_z);
    result = n[2:1] === m[1:0];
    `checkd(result, n_z == m_z);
    result = {n, m} === {expected, expected};
    `checkd(result, !n_z && !m_z);
    result = r.y === expected;
    `checkd(result, 0);
    result = r.y === m;
    `checkd(result, m_z);
    picked = 0;
    case (1'b1)
      (n === expected): picked = 1;
      default: picked = 2;
    endcase
    `checkd(picked, n_z ? 2 : 1);
  endtask

  initial begin
    #1;
    check(0, 1);
    m_oe = 1;
    #1;
    check(0, 0);
    n_oe = 0;
    #1;
    check(1, 0);
    m_oe = 0;
    #1;
    check(1, 1);
    // Outside a task
    if (n === expected) `stop;
    if (n !== m) `stop;
    force i.p = 4'h0;
    #1;
    check(0, 1);
    if (n !== expected) `stop;
    if (n === m) `stop;
    release i.p;
    #1;
    check(1, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
