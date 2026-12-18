// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Interface ports forced only in tasks, on a net the output of an instance drives, itself that of
// an instance in it: nets and ports of other modules compared only with variables, which a task
// of the top copies its argument to (IEEE 1800-2023 11.4.5)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc (
    inout wire [3:0] p
);
endinterface

module inner (
    output wire [3:0] q,
    input wire [3:0] d,
    input wire oe
);
  assign q = oe ? d : 'z;
endmodule

module driver (
    output wire [3:0] q,
    input wire [3:0] d,
    input wire oe
);
  inner u_inner (
      .q(q),
      .d(d),
      .oe(oe)
  );
endmodule

module dut (
    input wire [3:0] a
);
  wire [3:0] k;
  assign k = a;
endmodule

module pass (
    input wire [3:0] a,
    output wire [3:0] o
);
  assign o = a;
endmodule

module forcer (
    ifc x
);
  task take(); force x.p = 4'h2; endtask
  task take_z(); force x.p = 4'b0z10; endtask
  task free(); release x.p; endtask
endmodule

module t;
  wire [3:0] n;
  logic oe = 1;
  logic [3:0] data = 4'h7;
  logic [3:0] expected;

  driver u_driver (
      .q(n),
      .d(data),
      .oe(oe)
  );
  ifc i (.p(n));
  forcer u_forcer (.x(i));
  dut u_dut (.a(n));
  for (genvar g = 0; g < 2; ++g) begin : gen_dut
    dut u (.a(n));
  end

  // Through instances in a row
  wire [3:0] stage1;
  wire [3:0] stage2;
  pass u_pass1 (
      .a(n),
      .o(stage1)
  );
  pass u_pass2 (
      .a(stage1),
      .o(stage2)
  );
  dut u_last (.a(stage2));

  // Through an instance, then a driver that may be off
  logic enable = 1;
  wire [3:0] enabled;
  assign enabled = enable ? stage2 : 4'bz;

  // A two-state value has 0 for z
  typedef bit [3:0] bits_t;
  wire [3:0] two_state;
  assign two_state = bits_t'(n);

  task check(input logic [3:0] value, input logic same);
    expected = value;
    #1;
    `checkd(u_dut.k === expected, same);
    `checkd(u_dut.a !== expected, !same);
    `checkd(gen_dut[1].u.k === expected, same);
    `checkd(n === expected, same);
    `checkd(i.p === value, same);
    `checkd(stage2 === expected, same);
    `checkd(u_last.k !== expected, !same);
    `checkd(enabled === expected, same);
    `checkd(enabled === n, 1);
    `checkd(u_last.a === expected, same);
    `checkd({n, n} === {expected, expected}, same);
  endtask

  initial begin
    check(4'h7, 1);
    check(4'h6, 0);
    u_forcer.take();
    check(4'h2, 1);
    check(4'h7, 0);
    u_forcer.take_z();
    check(4'h2, 0);  // The value of a z bit is 0 here
    u_forcer.free();
    check(4'h7, 1);
    oe = 0;
    check(4'h0, 0);
    `checkd(u_dut.a === 4'h0, 0);
    `checkd(u_last.a === 4'h0, 0);
    `checkd({n, n} === 8'h0, 0);
    expected = 4'h0;
    #1;
    `checkd(two_state === expected, 1);
    `checkd(two_state === 4'h0, 1);
    `checkd($isunknown(two_state), 0);
    oe = 1;
    data = 4'h9;
    check(4'h9, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
