// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int x;
  function int get();
    return x;
  endfunction
endinterface

module t;
  ifc i[2] ();
  int g;
  // A function of an element selected by a signed index whose value, -2, and value taken as
  // unsigned, 2, both name no element
  assign g = i[2'(2)].get();
endmodule
