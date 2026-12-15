// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int a;
  int b;
  modport mp(input a);
endinterface

// The modport the connection names restricts the generic interface port
module GenericModule (
    interface p
);
  initial begin
    p.a = 3;
    p.b = 4;
  end
endmodule

module t;
  ifc i ();
  GenericModule u (.p(i.mp));
endmodule
