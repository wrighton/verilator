// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An always_comb is sensitive to an input port also if its instance connects that to the net of an
// output port the always_comb writes, as each has a continuous assignment (IEEE 1800-2023 23.3.3.2)

module plain (
    input logic [7:0] data,
    input logic [7:0] back,
    output logic [7:0] driven,
    output logic [7:0] result
);
  always_comb begin
    result = back;
    driven = data;
  end
endmodule

// Three turns through its own ports for each change of 'data'
module chain (
    input logic [7:0] data,
    input logic [2:0][7:0] back,
    output logic [2:0][7:0] driven,
    output logic [7:0] result
);
  always_comb begin
    result = back[2] + 8'd1;
    driven[2] = back[1] + 8'd1;
    driven[1] = back[0] + 8'd1;
    driven[0] = data;
  end
endmodule

// Read and written in functions
module func (
    input logic [7:0] data,
    input logic [7:0] back,
    output logic [7:0] driven,
    output logic [7:0] result
);
  function automatic logic [7:0] get();
    return back;
  endfunction
  function automatic void set(logic [7:0] value);
    driven = value;
  endfunction
  always_comb begin
    result = get();
    set(data);
  end
endmodule

// The wires are ports of a module between
module wrapper (
    input logic [7:0] data,
    input logic [7:0] back,
    output logic [7:0] driven,
    output logic [7:0] result
);
  plain u_plain (.*);
endmodule

interface bus;
  logic [7:0] value;
  modport source(output value);
  modport sink(input value);
endinterface

// Both ports are the same instance, so what is read is the variable written. Its only change is
// made by the always_comb itself, which is not waiting for one then, so 'result' is the value
// before the last change of 'data'
module ports (
    input logic [7:0] data,
    bus.sink back,
    bus.source driven,
    output logic [7:0] result
);
  always_comb begin
    result = back.value;
    driven.value = data;
  end
endmodule

// As above, by one name
module own (
    input logic [7:0] data,
    output logic [7:0] driven,
    output logic [7:0] result
);
  // verilator lint_off ALWCOMBORDER
  always_comb begin
    result = driven;
    driven = data;
  end
  // verilator lint_on ALWCOMBORDER
endmodule

// As above, written by a task, and through two of three ports
module ports_task (
    input logic [7:0] data,
    bus back,
    bus driven,
    bus other,
    output logic [7:0] result
);
  task automatic drive();
    driven.value = data;
    other.value = data;
  endtask
  always_comb begin
    result = back.value;
    drive();
  end
endmodule

// Reference ports are the variable connected to them
module refs (
    input logic [7:0] data,
    ref logic [7:0] back,
    ref logic [7:0] driven,
    output logic [7:0] result
);
  always_comb begin
    result = back;
    driven = data;
  end
endmodule

// An input port is not the variable connected to it
module port_iface (
    input logic [7:0] data,
    input logic [7:0] back,
    bus driven,
    output logic [7:0] result
);
  always_comb begin
    result = back;
    driven.value = data;
  end
endmodule

module own_iface (
    input logic [7:0] data,
    bus driven,
    output logic [7:0] result
);
  always_comb begin
    result = driven.value;
    driven.value = data;
  end
endmodule

module t;
  logic [7:0] data = 0;
  logic [7:0] prev;

  wire [7:0] net_plain;
  wire [7:0] res_plain;
  plain u_plain (
      .data(data),
      .back(net_plain),
      .driven(net_plain),
      .result(res_plain)
  );

  logic [7:0] var_plain;
  wire [7:0] res_var;
  plain u_var (
      .data(data),
      .back(var_plain),
      .driven(var_plain),
      .result(res_var)
  );

  wire [2:0][7:0] net_chain;
  wire [7:0] res_chain;
  chain u_chain (
      .data(data),
      .back(net_chain),
      .driven(net_chain),
      .result(res_chain)
  );

  wire [7:0] net_func;
  wire [7:0] res_func;
  func u_func (
      .data(data),
      .back(net_func),
      .driven(net_func),
      .result(res_func)
  );

  wire [7:0] net_wrapper;
  wire [7:0] res_wrapper;
  wrapper u_wrapper (
      .data(data),
      .back(net_wrapper),
      .driven(net_wrapper),
      .result(res_wrapper)
  );

  bus u_bus ();
  wire [7:0] res_ports;
  ports u_ports (
      .data(data),
      .back(u_bus),
      .driven(u_bus),
      .result(res_ports)
  );

  wire [7:0] net_own;
  wire [7:0] res_own;
  own u_own (
      .data(data),
      .driven(net_own),
      .result(res_own)
  );

  bus u_task_bus ();
  bus u_other_bus ();
  wire [7:0] res_ports_task;
  ports_task u_ports_task (
      .data(data),
      .back(u_task_bus),
      .driven(u_task_bus),
      .other(u_other_bus),
      .result(res_ports_task)
  );

  logic [7:0] var_refs;
  wire [7:0] res_refs;
  refs u_refs (
      .data(data),
      .back(var_refs),
      .driven(var_refs),
      .result(res_refs)
  );

  bus u_port_bus ();
  wire [7:0] res_port_iface;
  port_iface u_port_iface (
      .data(data),
      .back(u_port_bus.value),
      .driven(u_port_bus),
      .result(res_port_iface)
  );

  bus u_own_bus ();
  wire [7:0] res_own_iface;
  own_iface u_own_iface (
      .data(data),
      .driven(u_own_bus),
      .result(res_own_iface)
  );

  initial begin
    for (int i = 1; i < 20; ++i) begin
      #1;
      prev = data;
      data = 8'(i * 37);
      #1;
      `checkh(res_plain, data);
      `checkh(res_var, data);
      `checkh(res_chain, data + 8'd3);
      `checkh(res_func, data);
      `checkh(res_wrapper, data);
      `checkh(res_port_iface, data);
      `checkh(res_ports, prev);
      `checkh(res_ports_task, prev);
      `checkh(res_refs, prev);
      `checkh(net_own, data);
      `checkh(res_own, prev);
      `checkh(res_own_iface, prev);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
