// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class C;
  int v;
endclass

interface ifc;
  int a;
  int b;
  C obj;
  function automatic int hid();
    return a;
  endfunction
  function automatic int x();
    return 1;
  endfunction
  modport m(input a, input .x(b), input obj);
endinterface

// The modport the connection names gives the interface port its expression ports
// (IEEE 1800-2023 25.5.4)
module M (
    ifc p
);
  int y;
  initial begin
    p.x = 4;
    y = p.x();
  end
endmodule

// A port only a modport declares is not an item of the interface
module N (
    ifc p
);
  int y;
  initial y = p.x;
endmodule

module t;
  ifc i ();
  M u (.p(i.m));
  N n (.p(i));
endmodule
