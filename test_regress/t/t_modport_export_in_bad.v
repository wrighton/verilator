// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface bus_if;
  logic [7:0] data;

  modport provider(input.in_data(data), export task send(input logic [7:0] val));
  modport consumer(import task send(input logic [7:0] val));
endinterface

// An input expression port may not be written, also by an exported task's body
module driver (
    bus_if.provider port
);
  task port.send(input logic [7:0] val);
    port.in_data = val;
  endtask
endmodule

module t;
  bus_if bif ();
  driver drv (.port(bif.provider));
  initial bif.consumer.send(8'h5a);
endmodule
