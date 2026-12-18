// DESCRIPTION: Verilator: Verilog Test module
//
// Members of elements of arrays of instances and of generate blocks selected by signed constant
// indexes naming no element, where the index taken as unsigned names one: that element is
// selected, with a NONSTD warning, wherever the array is, and the element of the signed value is
// selected where the array has it
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  typedef enum int {
    EA = 5,
    EB = 6
  } e_t;
  int x;
  function int get();
    return x;
  endfunction
endinterface

interface outer;
  ifc i[4] ();
endinterface

// Through an interface-array port
module sp (
    ifc p[4],
    output int got[4]
);
  for (genvar k = 0; k < 4; ++k) begin : g
    assign got[k] = p[2'(k+1)].x;
  end
endmodule

// An array referred to downward
module sd;
  ifc i[4] ();
  for (genvar k = 0; k < 4; ++k) begin : g
    initial i[k].x = 20 + k;
  end
endmodule

// An array with both elements, signed and unsigned
module s2;
  ifc i[-2:3] ();
  for (genvar k = -2; k <= 3; ++k) begin : g
    initial i[k].x = 30 + k;
  end
endmodule

module t;
  ifc i[4] ();
  int got[4];
  // A ring of the instances, each next one by an index of two bits, signed as its genvar
  for (genvar k = 0; k < 4; ++k) begin : g
    initial i[k].x = k;
    assign got[k] = i[2'(k+1)].x;
  end
  // The same through a port, in a generate if and for, of generate blocks, nested and downward
  int gotp[4];
  sp up (
      i,
      gotp
  );
  int gotif[4];
  if (1) begin : gi
    ifc j[4] ();
    for (genvar k = 0; k < 4; ++k) begin : g
      initial j[k].x = 10 + k;
      assign gotif[k] = j[2'(k+1)].x;
    end
  end
  int gotfor[4];
  for (genvar m = 0; m < 1; ++m) begin : gf
    ifc j[4] ();
    for (genvar k = 0; k < 4; ++k) begin : g
      initial j[k].x = 40 + k;
      assign gotfor[k] = j[2'(k+1)].x;
    end
  end
  int gotb[4];
  for (genvar k = 0; k < 4; ++k) begin : gb
    int x = 50 + k;
  end
  for (genvar k = 0; k < 4; ++k) begin : h
    assign gotb[k] = gb[2'(k+1)].x;
  end
  outer o ();
  int goto[4];
  for (genvar k = 0; k < 4; ++k) begin : go
    initial o.i[k].x = 60 + k;
    assign goto[k] = o.i[2'(k+1)].x;
  end
  sd ud ();
  int gotd[4];
  for (genvar k = 0; k < 4; ++k) begin : gd
    assign gotd[k] = ud.i[2'(k+1)].x;
  end
  // Two dimensions, wrapping in either or both
  ifc i2[4][4] ();
  int got2[4];
  for (genvar a = 0; a < 4; ++a) begin : ga
    for (genvar b = 0; b < 4; ++b) begin : gb
      initial i2[a][b].x = 10 * a + b;
    end
  end
  for (genvar k = 0; k < 4; ++k) begin : g2
    assign got2[k] = i2[2'(k+1)][2'(k+2)].x;
  end
  int got22[4];
  for (genvar k = 0; k < 4; ++k) begin : g22
    assign got22[k] = i2[2'(k+1)][2'(k+1)].x;
  end
  // A function of an element
  int gotf[4];
  for (genvar k = 0; k < 4; ++k) begin : gfn
    assign gotf[k] = i[2'(k+1)].get();
  end
  // An enumeration item of an element
  int gote[4];
  for (genvar k = 0; k < 4; ++k) begin : ge
    assign gote[k] = i[2'(k+1)].EB;
  end
  // The element of the signed value of another module's array holding it, beside an array of
  // the name here holding only the unsigned one
  s2 s ();
  int gots;
  assign gots = s.i[2'(2)].x;
  initial begin
    #2;
    `checkd(got[0], 1);
    `checkd(got[1], 2);
    `checkd(got[2], 3);
    `checkd(got[3], 0);
    `checkd(gotp[1], 2);
    `checkd(gotp[2], 3);
    `checkd(gotif[1], 12);
    `checkd(gotif[2], 13);
    `checkd(gotfor[1], 42);
    `checkd(gotfor[3], 40);
    `checkd(gotb[1], 52);
    `checkd(gotb[2], 53);
    `checkd(goto[1], 62);
    `checkd(goto[2], 63);
    `checkd(gotd[1], 22);
    `checkd(gotd[2], 23);
    `checkd(got2[0], 12);
    `checkd(got2[1], 23);
    `checkd(got2[2], 30);
    `checkd(got2[3], 1);
    `checkd(got22[0], 11);
    `checkd(got22[1], 22);
    `checkd(got22[2], 33);
    `checkd(got22[3], 0);
    `checkd(gote[1], 6);
    `checkd(gotf[1], 2);
    `checkd(gotf[2], 3);
    `checkd(gots, 28);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
