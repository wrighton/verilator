// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A member written by a blocking and a nonblocking assignment at the same edge. Combinational
// logic reading it through a virtual interface has the value of the nonblocking assignment, as
// logic reading it directly has. Checked at the other edge. Most cases assign a value that changes
// every fourth cycle, and otherwise restores the one from before the blocking assignment.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Each case has its own interface type
interface Iface #(
    parameter int ID = 0
);
  int x = 0;
  int y = 0;
  int a[2] = '{0, 0};
  function automatic int get();
    return x;
  endfunction
  task automatic put(input int value);
    x <= value;
  endtask
endinterface

class Holder;
  virtual Iface #(12) v;
  function new(virtual Iface #(12) v);
    this.v = v;
  endfunction
  function int get();
    return v.x;
  endfunction
endclass

module sub (
    input logic clk,
    input int cyc
);
  // verilator lint_off BLKANDNBLK
  // verilator lint_off BLKSEQ
  // verilator lint_off MULTIDRIVEN

  // Read together with a member that has no nonblocking assignment, through another virtual
  // interface than assigned
  Iface #(0) i0 ();
  virtual Iface #(0) v0 = i0;
  virtual Iface #(0) w0 = i0;
  int direct0;
  int via0;
  always @(posedge clk) begin
    v0.x = 170;
    v0.x <= cyc / 4;
  end
  always @(posedge clk) w0.y = cyc;
  always_comb direct0 = i0.y + i0.x;
  always_comb via0 = w0.y + w0.x;
  always @(negedge clk) begin
    `checkh(direct0, (cyc - 1) + (cyc - 1) / 4);
    `checkh(via0, (cyc - 1) + (cyc - 1) / 4);
  end

  // Read in an inlined function, and in a method of the interface
  Iface #(1) i1 ();
  virtual Iface #(1) v1 = i1;
  int direct1;
  int func1;
  int method1;
  function automatic int read1();
    return v1.x;
  endfunction
  always @(posedge clk) begin
    v1.x = 170;
    v1.x <= cyc / 4;
  end
  always_comb direct1 = i1.x;
  always_comb func1 = read1();
  always_comb method1 = v1.get();
  always @(negedge clk) begin
    `checkh(direct1, (cyc - 1) / 4);
    `checkh(func1, (cyc - 1) / 4);
    `checkh(method1, (cyc - 1) / 4);
  end

  // Read in a function that is given the virtual interface
  Iface #(2) i2 ();
  virtual Iface #(2) v2 = i2;
  int direct2;
  int func2;
  function automatic int read2(input virtual Iface #(2) v);
    // verilator no_inline_task
    return v.x;
  endfunction
  always @(posedge clk) begin
    v2.x = 170;
    v2.x <= cyc / 4;
  end
  always_comb direct2 = i2.x;
  always_comb func2 = read2(v2);
  always @(negedge clk) begin
    `checkh(direct2, (cyc - 1) / 4);
    `checkh(func2, (cyc - 1) / 4);
  end

  // The nonblocking assignment first
  Iface #(3) i3 ();
  virtual Iface #(3) v3 = i3;
  int direct3;
  int via3;
  always @(posedge clk) begin
    v3.x <= cyc / 4;
    v3.x = 170;
  end
  always_comb direct3 = i3.x;
  always @* via3 = v3.x;
  always @(negedge clk) begin
    `checkh(direct3, (cyc - 1) / 4);
    `checkh(via3, (cyc - 1) / 4);
  end

  // Nonblocking in a task of the interface, at the other edge
  Iface #(4) i4 ();
  virtual Iface #(4) v4 = i4;
  int direct4;
  int via4;
  always @(negedge clk) begin
    v4.x = 170 + cyc;
    v4.put(cyc / 8);
  end
  always_comb direct4 = i4.x;
  always_comb via4 = v4.x;
  always @(posedge clk) begin
    `checkh(direct4, cyc / 8);
    `checkh(via4, cyc / 8);
  end

  // Both assignments through the virtual interface that the logic reads
  Iface #(5) i5 ();
  virtual Iface #(5) v5 = i5;
  int direct5;
  int via5;
  always @(posedge clk) begin
    v5.x = 170;
    v5.x <= cyc / 4;
  end
  always_comb direct5 = i5.x;
  always_comb via5 = v5.x;
  always @(negedge clk) begin
    `checkh(direct5, (cyc - 1) / 4);
    `checkh(via5, (cyc - 1) / 4);
  end

  // Assigned directly by the blocking assignment
  Iface #(6) i6 ();
  virtual Iface #(6) v6 = i6;
  int direct6;
  int via6;
  always @(posedge clk) begin
    i6.x = 170;
    v6.x <= cyc / 4;
  end
  always_comb direct6 = i6.x;
  always_comb via6 = v6.x;
  always @(negedge clk) begin
    `checkh(direct6, (cyc - 1) / 4);
    `checkh(via6, (cyc - 1) / 4);
  end

  // Assigned directly by the nonblocking assignment
  Iface #(7) i7 ();
  virtual Iface #(7) v7 = i7;
  int direct7;
  int via7;
  always @(posedge clk) begin
    v7.x = 170;
    i7.x <= cyc / 4;
  end
  always_comb direct7 = i7.x;
  always_comb via7 = v7.x;
  always @(negedge clk) begin
    `checkh(direct7, (cyc - 1) / 4);
    `checkh(via7, (cyc - 1) / 4);
  end

  // An element of an unpacked array
  Iface #(8) i8 ();
  virtual Iface #(8) v8 = i8;
  int direct8;
  int via8;
  always @(posedge clk) begin
    v8.a[1] = 170;
    v8.a[1] <= cyc / 4;
  end
  always_comb direct8 = i8.a[1];
  always_comb via8 = v8.a[1];
  always @(negedge clk) begin
    `checkh(direct8, (cyc - 1) / 4);
    `checkh(via8, (cyc - 1) / 4);
  end

  // An array of virtual interfaces
  Iface #(9) i9[2] ();
  virtual Iface #(9) v9[2];
  int direct9;
  int via9;
  initial begin
    v9[0] = i9[0];
    v9[1] = i9[1];
  end
  always @(posedge clk) begin
    v9[1].x = 170;
    v9[1].x <= cyc / 4;
  end
  always_comb direct9 = i9[1].x;
  always_comb via9 = v9[1] == null ? 0 : v9[1].x;
  always @(negedge clk) begin
    `checkh(direct9, (cyc - 1) / 4);
    `checkh(via9, (cyc - 1) / 4);
  end

  // The logic also writes another element
  Iface #(10) i10 ();
  virtual Iface #(10) v10 = i10;
  int direct10;
  int via10;
  always @(posedge clk) begin
    v10.a[1] = 170;
    v10.a[1] <= cyc / 4;
  end
  always_comb direct10 = i10.a[1];
  always @* begin
    i10.a[0] = v10.a[1] + 1;
    via10 = v10.a[1];
  end
  always @(negedge clk) begin
    `checkh(direct10, (cyc - 1) / 4);
    `checkh(via10, (cyc - 1) / 4);
    `checkh(i10.a[0], (cyc - 1) / 4 + 1);
  end

  // Read through a virtual interface of an object, and in a method of the object
  Iface #(12) i12 ();
  Holder h12 = new(i12);
  int direct12;
  int via12;
  int method12;
  always @(posedge clk) begin
    h12.v.x = 170;
    h12.v.x <= cyc / 4;
  end
  always_comb direct12 = i12.x;
  always_comb via12 = h12.v.x;
  always_comb method12 = h12.get();
  always @(negedge clk) begin
    `checkh(direct12, (cyc - 1) / 4);
    `checkh(via12, (cyc - 1) / 4);
    `checkh(method12, (cyc - 1) / 4);
  end

  // The logic also triggers an event, which the clocked logic tests
  Iface #(13) i13 ();
  virtual Iface #(13) v13 = i13;
  event ev13;
  int direct13;
  int via13;
  always @(posedge clk) begin
    v13.x = 170;
    v13.x <= ev13.triggered && cyc > 100 ? 0 : cyc / 4;
  end
  always_comb direct13 = i13.x;
  always_comb begin
    via13 = v13.x;
    ->ev13;
  end
  always @(negedge clk) begin
    `checkh(direct13, (cyc - 1) / 4);
    `checkh(via13, (cyc - 1) / 4);
  end

  // Clocked logic reads it too, at the other edge
  Iface #(11) i11 ();
  virtual Iface #(11) v11 = i11;
  int direct11;
  int via11;
  int clocked11 = 0;
  always @(posedge clk) begin
    v11.x = 170;
    v11.x <= cyc / 4;
  end
  always_comb direct11 = i11.x;
  always_comb via11 = v11.x;
  always @(negedge clk) begin
    `checkh(clocked11, (cyc - 2) / 4);
    clocked11 <= v11.x;
    `checkh(direct11, (cyc - 1) / 4);
    `checkh(via11, (cyc - 1) / 4);
  end
endmodule

module t (
`ifndef TEST_TIMING
    input logic clk
`endif
);
`ifdef TEST_TIMING
  logic clk = 1'b0;
  always #5 clk = ~clk;
`endif
  int cyc = 1;
  sub u_sub (.*);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 30) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
