// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module r_in (
    input wire [6:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_inout (
    inout wire [6:0] e,
    input logic en
);
  assign e = en ? 7'h03 : 'z;
  wire [6:0] m = 7'($countbits(e, 1'bz));
endmodule

module r_out (
    output wire [6:0] y,
    input logic [6:0] v
);
  assign y = v;
  wire [6:0] m = 7'($countbits(y, 1'bz));
endmodule

module t (
    input logic en
);
  wire [6:0] b = en ? 7'h05 : 'z;
  int calls = 0;
  function automatic logic ctl();
    ++calls;
    return en;
  endfunction
  int cn;
  initial cn = $countbits(b, 1'bz, ctl());
  r_in ri (b);
  wire [6:0] e;
  r_inout ro (
      e,
      en
  );
  wire [6:0] y;
  r_out rt (
      y,
      b
  );
endmodule
