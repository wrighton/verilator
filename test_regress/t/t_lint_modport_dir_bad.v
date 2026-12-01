// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2017 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

class Obj;
endclass

interface dummy_if ();
  logic signal;
  Obj h;

  modport slave
    (output signal);

  modport master
    (input signal, input h);
endinterface: dummy_if

module sub
  (
  input wire  signal_i,
  output wire signal_o,

  dummy_if.master dummy_in,
  dummy_if.slave dummy_out,
  dummy_if dummy_port
  );

  assign dummy_in.signal = signal_i;
  initial dummy_in.h = new;
  assign dummy_port.master.signal = signal_i;
  assign signal_o = dummy_out.signal;

  // A clocking block output whose target is an input-only modport member
  clocking cb @(posedge signal_i);
    output w = dummy_in.signal;
  endclocking
endmodule


module t (/*AUTOARG*/
  // Outputs
  signal_o,
  // Inputs
  signal_i
  );
  input signal_i;
  output signal_o;

  dummy_if dummy_if ();

  sub sub
    (
    .signal_i(signal_i),
    .signal_o(signal_o),
    .dummy_in(dummy_if),
    .dummy_out(dummy_if),
    .dummy_port(dummy_if)
    );

endmodule
