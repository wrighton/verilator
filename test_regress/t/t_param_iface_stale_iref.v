// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An interface whose instances a generate branch not taken deletes, and an instance of an
// interface with an interface port connected to an instance declared after it, so specialized
// first without and then with the interface of its pin

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface bus_if #(
    int W = 8
) ();
  logic [W-1:0] d;
endinterface

interface port_if #(
    int W = 8
) (
    bus_if bus
);
  function automatic int width();
    return $bits(bus.d);
  endfunction
  function automatic logic [W-1:0] read();
    return bus.d;
  endfunction
endinterface

interface harness ();
  localparam int CFG = 0;
  if (CFG == 0) begin : g
    port_if #(.W(32)) c_vip (c);
    bus_if #(.W(32)) c ();
  end else begin : g
    bus_if #(.W(64)) c ();
  end
endinterface

module t;
  localparam logic [31:0] VALUE = 32'ha5c3_0f96;
  harness h ();
  initial begin
    h.g.c.d = VALUE;
    #1;
    `checkd(h.g.c_vip.width(), 32);
    `checkd(h.g.c_vip.read(), VALUE);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
