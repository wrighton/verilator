// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An access through a virtual interface or class handle may be to a variable
// also referenced directly, so values must not be propagated across it

interface ifc (
    output logic o
);
  logic s;
endinterface

interface outer (
    output logic o
);
  ifc sub (o);
endinterface

class Cls;
  int m;
  function void write(Cls h);
    m = 0;
    h.m = 1;
    `checkd(m, 1);
    m = 0;
    if (h != null) h.m = 1;
    `checkd(m, 1);
  endfunction
  function int read(Cls h);
    int x;
    m = 5;
    x = h.m;
    m = 2;
    return x;
  endfunction
endclass

module t;
  logic o, so;
  ifc i (o);
  outer u (so);
  virtual ifc vi;
  Cls c;
  Cls objs[2];
  Cls h;
  int idx;
  int nchanged;

  import "DPI-C" context function void dpi_set_s();
  export "DPI-C" function set_s;
  function static void set_s();
    virtual ifc writer;
    writer = i;
    writer.s = 1;
  endfunction

  initial begin
    i.s = 0;
    vi = i;
    vi.s = 1;
    `checkd(i.s, 1);
    i.o = 0;
    vi.o = 1;
    `checkd(i.o, 1);
    i.s = 0;
    if (vi != null) vi.s = 1;
    `checkd(i.s, 1);
    u.sub.o = 0;
    vi = u.sub;
    vi.o = 1;
    `checkd(u.sub.o, 1);
    c = new;
    c.write(c);
    `checkd(c.read(c), 5);
    // Conditionals of one condition, around writes through another handle to the object
    foreach (objs[k]) objs[k] = new;
    idx = 1;
    nchanged = 0;
    objs[1].m = 6;
    if (objs[1].m != 6) `stop;
    h = objs[idx];
    h.m = 2;
    if (objs[1].m != 6) ++nchanged;
    objs[idx].m = 3;
    if (objs[1].m != 6) ++nchanged;
    `checkd(nchanged, 2);
    // Conditionals of one condition, the first writing what the condition reads
    begin
      int n;
      vi = i;
      i.s = 0;
      n = 0;
      if (vi.s == 0) i.s = 1;
      if (vi.s == 0) ++n;
      `checkd(n, 0);
      i.s = 0;
      n = 0;
      if (i.s == 0) vi.s = 1;
      if (i.s == 0) ++n;
      `checkd(n, 0);
    end
    begin
      Cls hobjs[2];
      Cls hh;
      int n;
      foreach (hobjs[k]) hobjs[k] = new;
      hh = hobjs[idx];
      hobjs[1].m = 0;
      n = 0;
      if (hobjs[1].m == 0) hh.m = 1;
      if (hobjs[1].m == 0) ++n;
      `checkd(n, 0);
      hh.m = 0;
      n = 0;
      if (hh.m == 0) hobjs[idx].m = 1;
      if (hh.m == 0) ++n;
      `checkd(n, 0);
    end
    // A read through a handle after an import whose export writes the variable through
    // another handle sees the write, both as a plain conditional and as one to merge with
    begin
      int nbefore;
      int nafter;
      vi = i;
      i.s = 0;
      nbefore = 0;
      nafter = 0;
      if (vi.s == 0) ++nbefore;
      dpi_set_s();
      if (vi.s == 0) ++nafter;
      `checkd(nbefore, 1);
      `checkd(nafter, 0);
      i.s = 0;
      nafter = 0;
      if (vi.s == 0) dpi_set_s();
      if (vi.s == 0) ++nafter;
      `checkd(nafter, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
