// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An always_comb follows an input port that the parent module connects to the
// net one of its own output ports drives, though the two ports are one variable
// once their connections are resolved.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// verilator lint_off UNOPTFLAT

// Plain statements
module sub_plain (
    input logic [2:0] data,
    input logic [2:0] fb,
    output logic [2:0] drv,
    output logic [2:0] res
);
  always_comb begin
    res = fb;
    drv = data;
  end
endmodule

// The read is in a function called, and through a dynamic loop
module sub_func (
    input logic [2:0] data,
    input logic [2:0] fb,
    output logic [2:0] drv,
    output logic [2:0] res
);
  function automatic logic [2:0] count();
    int i;
    i = 0;
    while (i < int'(fb)) i++;
    return 3'(i);
  endfunction
  always_comb begin
    res = count();
    drv = data;
  end
endmodule

// The write is in a task called
module sub_task (
    input logic [2:0] data,
    input logic [2:0] fb,
    output logic [2:0] drv,
    output logic [2:0] res
);
  task drive();
    drv = data;
  endtask
  always_comb begin
    res = fb;
    drive();
  end
endmodule

// The part written is not known
module sub_part (
    input logic [2:0] data,
    input logic [2:0] fb,
    output logic [2:0] drv,
    output logic [2:0] res
);
  always_comb begin
    res = {fb[2], fb[1:0]};
    drv = '0;
    drv[data[1:0]] = data[data[1:0]];
    drv = data;
  end
endmodule

// The parts read are other than those written later, or are written before, so
// nothing needs to follow
module sub_apart (
    input logic [2:0] data,
    input logic [2:0] fb,
    output logic [2:0] drv,
    output logic [2:0] res
);
  always_comb begin
    drv[1:0] = data[1:0];
    res[1:0] = fb[1:0];
    drv[2] = data[2];
    res[2] = fb[2];
  end
endmodule

// Elements of unpacked arrays: the read of the first is before its write, that of the second
// after it
module sub_elem (
    input logic [2:0] data,
    input logic [2:0] fb[2],
    output logic [2:0] drv[2],
    output logic [2:0] res[2]
);
  always_comb begin
    res[0] = fb[0];
    drv[0] = data;
    drv[1] = ~data;
    res[1] = fb[1];
  end
endmodule

// Each element is written before it is read, so nothing needs to follow
module sub_elem_apart (
    input logic [2:0] data,
    input logic [2:0] fb[2],
    output logic [2:0] drv[2],
    output logic [2:0] res[2]
);
  always_comb begin
    drv[0] = data;
    res[0] = fb[0];
    drv[1] = ~data;
    res[1] = fb[1];
  end
endmodule

// Read by the parent, through a hierarchical reference
module sub_xref (
    input logic [2:0] fb
);
endmodule

// The read is of the variable that keeps its name, the write of a port connected to it
module sub_upward (
    input logic [2:0] data,
    ref logic [2:0] drv,
    output logic [2:0] res
);
  always_comb begin
    res = t.lb_upward;
    drv = data;
  end
endmodule

module t;
  logic clk = 1'b0;
  always #1 clk = ~clk;

  logic [2:0] data = '0;
  always @(posedge clk) data <= data + 3'd3;

  wire [2:0] lb_plain, lb_func, lb_task, lb_part, lb_apart;
  wire [2:0] res_plain, res_func, res_task, res_part, res_apart;
  sub_plain u_plain (.data, .fb(lb_plain), .drv(lb_plain), .res(res_plain));
  sub_func u_func (.data, .fb(lb_func), .drv(lb_func), .res(res_func));
  sub_task u_task (.data, .fb(lb_task), .drv(lb_task), .res(res_task));
  sub_part u_part (.data, .fb(lb_part), .drv(lb_part), .res(res_part));
  sub_apart u_apart (.data, .fb(lb_apart), .drv(lb_apart), .res(res_apart));
  wire [2:0] lb_elem[2], lb_elem_apart[2], res_elem[2], res_elem_apart[2];
  sub_elem u_elem (.data, .fb(lb_elem), .drv(lb_elem), .res(res_elem));
  logic [2:0] lb_xref, lb_upward, res_xref;
  wire [2:0] res_upward;
  sub_xref u_xref (.fb(lb_xref));
  always_comb begin
    res_xref = u_xref.fb;
    lb_xref = data;
  end
  sub_upward u_upward (.data, .drv(lb_upward), .res(res_upward));
  sub_elem_apart u_elem_apart (.data, .fb(lb_elem_apart), .drv(lb_elem_apart),
                               .res(res_elem_apart));

  initial begin
    repeat (8) begin
      @(negedge clk);
      `checkh(res_plain, data);
      `checkh(res_func, data);
      `checkh(res_task, data);
      `checkh(res_part, data);
      `checkh(res_apart, data);
      `checkh(res_elem[0], data);
      `checkh(res_elem[1], ~data);
      `checkh(res_xref, data);
      `checkh(res_upward, data);
      `checkh(res_elem_apart[0], data);
      `checkh(res_elem_apart[1], ~data);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
