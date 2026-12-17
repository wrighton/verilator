// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A pulled net of an interface driven through an interface reference with the strength of its
// pull

interface pulled;
  tri0 [1:0] d;
endinterface

module pull_drv (
    pulled i,
    input logic en
);
  assign (pull0, pull1) i.d = en ? 2'b11 : 2'bzz;
endmodule

module t (
    input logic en
);
  pulled p ();
  pull_drv u_pull (
      .i(p),
      .en(en)
  );
endmodule
