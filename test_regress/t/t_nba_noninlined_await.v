// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An NBA at time 0 is committed at time 0, also in a process that later calls a task not inlined,
// with a timing control
module sub;
  /*verilator no_inline_module*/
  bit y;
  task automatic pause();
    /*verilator no_inline_task*/
    #2;
  endtask
  initial begin
    y <= 1'b1;
    #1 `checkh(y, 1);
    pause();
  end

  // An NBA to a variable of the module by a task not inlined is seen by other logic
  bit [6:0] z;
  bit [6:0] z_next;
  bit [2:0] hi;
  bit [3:0] lo;
  bit [15:0] swapped;
  always_comb z_next = z + 1;
  task automatic set(input bit [6:0] value);
    /*verilator no_inline_task*/
    z <= value;
    {hi, lo} <= value;
    {<<8{swapped}} <= {9'h0, value};
  endtask
  initial begin
    for (int i = 0; i < 3; ++i) begin
      set(7'(5 + i * 60));
      `checkh(z, i == 0 ? 0 : 7'(5 + (i - 1) * 60));
      #1;
      `checkh(z, 7'(5 + i * 60));
      `checkh(z_next, 7'(6 + i * 60));
      `checkh({hi, lo}, z);
      `checkh(swapped, {1'b0, z, 8'h0});
    end
  end

  // An NBA in a function called by combinational logic
  bit [6:0] in;
  bit [6:0] out;
  function void set_out(input bit [6:0] value);
    // verilator lint_off COMBDLY
    out <= value;
    // verilator lint_on COMBDLY
  endfunction
  always_comb set_out(~in);
  initial begin
    for (int i = 0; i < 3; ++i) begin
      in = 7'(5 + i * 60);
      #1;
      `checkh(out, ~in);
    end
  end
endmodule

module t;
  bit a;
  bit clk;
  assign #10 clk = ~clk;

  class Bar;
    task automatic wait_posedge();
      @(posedge clk);
    endtask
  endclass

  Bar bar;
  sub sub_i ();

  task static foo();
    bar.wait_posedge();
    a <= 1'b1;
    bar.wait_posedge();
    `checkh(a, 1);
  endtask

  initial begin
    bar = new;
    foo();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
