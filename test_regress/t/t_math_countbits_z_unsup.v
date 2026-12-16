// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module r_outp (
    output wire [2:0] y
);
  logic q = 1'b1;
  assign y[0] = q;
  wire [6:0] m = 7'($countbits(y, 1'bz));
endmodule

module r_pass (
    input wire [6:0] i,
    output wire [6:0] o
);
  assign o = i;
endmodule

module r_cat (
    input wire [1:0] p,
    output wire [2:0] y
);
  assign y = {p, 1'b0};
endmodule

module r_count (
    input wire [2:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_relay (
    input wire [2:0] p
);
  wire [2:0] v = p;
  r_count u (v);
endmodule

module r_procout (
    input wire [2:0] p,
    output logic [2:0] y
);
  always_comb y = p;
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
  logic [6:0] v;
  r_pass rpv (
      b,
      v
  );
  wire [6:0] cv = 7'($countbits(v, 1'bz));
  wire [9:0] x;
  r_pass rpx (
      b,
      x[6:0]
  );
  assign x[9:7] = 3'b101;
  wire [6:0] cx = 7'($countbits(x, 1'bz));
  wire [2:0] yp;
  r_outp rop (yp);
  logic [6:0] vc;
  assign vc = b;
  wire [6:0] cvc = 7'($countbits(vc, 1'bz));
  wire [2:0] yc;
  r_cat rcc (
      b[1:0],
      yc
  );
  r_count rcy (yc);
  wire [2:0] yr;
  r_cat rcr (
      b[1:0],
      yr
  );
  r_relay rr (yr);
  wire [2:0] yo;
  r_procout rpo (
      b[2:0],
      yo
  );
endmodule
