// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module r_outp (
    output wire [2:0] y,
    input logic v
);
  assign y[0] = v;
  wire [6:0] m = 7'($countbits(y, 1'bz));
endmodule

module t (
    input logic en
);
  wire [6:0] b = en ? 7'h05 : 'z;
  wire [6:0] cn = 7'($countbits(b, 1'bz, en));
  wire [2:0] yp;
  r_outp rop (
      yp,
      en
  );
endmodule
