// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

interface bus_if;
  logic [7:0] data;

  modport provider(output data, export task send(input logic [7:0] val));
endinterface

// Error 1: 'clk' is a plain wire port, not an interface port
module driver1 (
    bus_if.provider port,
    input logic clk
);
  task clk.send(input logic [7:0] val);  // lint_off: UNUSED
    port.data = val;
  endtask
endmodule

// Error 2: 'nonexistent' is not a port on this module
module driver2 (
    bus_if.provider port
);
  task nonexistent.send(input logic [7:0] val);
    port.data = val;
  endtask
endmodule

interface bus_if_noexport;
  logic [7:0] data;

  modport provider(output data);
endinterface

// Error 3: no export prototype for 'send' in interface
module driver3 (
    bus_if_noexport.provider port
);
  task port.send(input logic [7:0] val);
    port.data = val;
  endtask
endmodule

interface bus_if_alias;
  logic [7:0] data;

  modport provider(export task send(input logic [7:0] val));
  modport other(output.alias_data(data));
endinterface

// Error 4: 'other' does not export 'send', so its expression ports do not apply
module driver4 (
    bus_if_alias.other port
);
  task port.send(input logic [7:0] val);
    port.alias_data = val;
  endtask
endmodule

interface bus_if_later;
  logic [7:0] a;

  modport provider(output.b(a), export task send(input logic [7:0] val));
endinterface

// Error 5: a reference through the port before a block named like the port is not resolved
module driver5 (
    bus_if_later.provider port
);
  task port.send(input logic [7:0] val);
    port.b = val;
    begin : port
      logic [7:0] b;
      b = 8'h11;
    end
  endtask
endmodule

module t;
  bus_if bif ();
  logic clk;
  driver1 drv1 (
      .port(bif.provider),
      .clk(clk)
  );
  driver2 drv2 (.port(bif.provider));
  bus_if_noexport bif2 ();
  driver3 drv3 (.port(bif2.provider));
  bus_if_alias bif3 ();
  driver4 drv4 (.port(bif3.other));
  bus_if_later bif5 ();
  driver5 drv5 (.port(bif5.provider));
endmodule
