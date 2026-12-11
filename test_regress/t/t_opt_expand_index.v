// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A wide value assigned to an array element, or to a part of one, whose index reads the array,
// so writing the value changes the index: the element is selected once, before the write
// (IEEE 1800-2023 10.4.1). Each first word written flips the index.

typedef struct packed {
  bit [31:0] tag;
  bit [96:0] data;
} packed_t;

typedef struct {bit [94:0] arr[2];} unpacked_t;

class Box;
  bit [128:0] a[2];
  unpacked_t s;
  function automatic void write_part(bit [93:0] v);
    a[a[0][1]][94:1] = v;
  endfunction
  function automatic void write_member(bit [94:0] v);
    s.arr[s.arr[0][0]] = v;
  endfunction
  function automatic void write_from(Box o, bit [127:0] v);
    a[o.a[0][1]][128:1] = v;
  endfunction
endclass

module sub;
  /*verilator no_inline_module*/
  bit [128:0] a[2];
  bit go;
  bit [128:0] v;
  // In instance 'src', the index reads the array written, through a hierarchical path
  always @(posedge go) a[t.src.a[0][1]] = v;
endmodule

module t;
  sub src ();
  sub dst ();

  bit [128:0] parr2[2];

  // A wide argument of a public task is a C array
  // verilator lint_off UNOPTPUBLIC
  task automatic write_public(input bit [128:0] v);
    /*verilator public*/
    parr2[parr2[0][1]] = v;
  endtask

  task automatic write_public_part(input bit [127:0] v);
    /*verilator public*/
    parr2[parr2[0][1]][128:1] = v;
  endtask

  // verilator lint_on UNOPTPUBLIC

  function automatic bit [94:0] rnd();
    bit [95:0] r;
    r = 96'($urandom);
    r = (r << 32) | 96'($urandom);
    r = (r << 32) | 96'($urandom);
    return r[94:0];
  endfunction

  initial begin
    // A variable index that is 0, so that arrays are not split into variables
    int k;
    k = int'($test$plusargs("NO_SUCH_PLUSARG"));
    for (int i = 0; i < 4; ++i) begin
      // The value reads the element the index reads
      begin
        bit [94:0] m[2];
        bit [94:0] old0;
        bit [94:0] old1;
        m[0] = rnd();
        m[1] = rnd();
        old0 = m[0];
        old1 = m[1];
        m[m[0][0]] = {m[0][94:1] + 94'h1, 1'b1};
        `checkh(m[old0[0]], {old0[94:1] + 94'h1, 1'b1});
        `checkh(m[!old0[0]], old0[0] ? old0 : old1);
      end
      // Only the index reads the array, a non-power-of-two width
      begin
        bit [254:0] m[2];
        bit [254:0] v;
        v = {rnd(), rnd(), 65'(rnd())};
        v[0] = 1'b1;
        m[0] = 0;
        m[1] = 0;
        m[m[0][0]] = v;
        `checkh(m[0], v);
        `checkh(m[1], 255'h0);
      end
      // Two dimensions, the outer or the inner index reading the array
      begin
        bit [94:0] m[2][2];
        bit [94:0] v;
        v = rnd();
        v[0] = 1'b1;
        m[k][0] = 0;
        m[k][1] = 0;
        m[1][0] = 0;
        m[m[k][0][0]][k] = v;
        `checkh(m[0][0], v);
        `checkh(m[1][0], 95'h0);
        m[k][0] = 0;
        m[k][m[k][0][0]] = v;
        `checkh(m[0][0], v);
        `checkh(m[0][1], 95'h0);
      end
      // An index of an operation, an array of a descending range
      begin
        bit [94:0] m[1:0];
        bit [94:0] v;
        v = rnd();
        v[0] = 1'b0;
        m[0] = 95'h1;
        m[1] = 0;
        m[~m[0][0]] = v;
        `checkh(m[0], v);
        `checkh(m[1], 95'h0);
      end
      // A part of the element, of constant or variable position
      begin
        bit [128:0] m[2];
        bit [93:0] v;
        v = 94'(rnd());
        v[0] = 1'b1;
        m[0] = 0;
        m[1] = 0;
        m[m[0][1]][94:1] = v;
        `checkh(m[0], {34'h0, v, 1'b0});
        `checkh(m[1], 129'h0);
        m[0] = 0;
        m[m[0][1]][40:1] = v[39:0];
        `checkh(m[0], {88'h0, v[39:0], 1'b0});
        `checkh(m[1], 129'h0);
        m[0] = 0;
        m[m[0][1]][k+1+:70] = v[69:0];
        `checkh(m[0], {58'h0, v[69:0], 1'b0});
        `checkh(m[1], 129'h0);
      end
      // A packed array element, and a field of a packed structure element
      begin
        bit [1:0][64:0] pm[2];
        packed_t pa[2];
        bit [96:0] v;
        v = {rnd(), 2'(rnd())};
        v[1] = 1'b1;
        pm[0] = 0;
        pm[1] = 0;
        pm[pm[0][0][1]][0] = v[64:0];
        `checkh(pm[0], {65'h0, v[64:0]});
        `checkh(pm[1], 130'h0);
        pm[0] = 0;
        pm[pm[0][0][1]][1:0] = {v[64:0], v[64:0]};
        `checkh(pm[0], {v[64:0], v[64:0]});
        `checkh(pm[1], 130'h0);
        pa[0] = 0;
        pa[1] = 0;
        pa[pa[0].data[1]].data = v;
        `checkh(pa[0].data, v);
        `checkh(pa[1], 129'h0);
      end
      // An array member of an unpacked structure element
      begin
        unpacked_t sa[2];
        bit [94:0] v;
        v = rnd();
        v[0] = 1'b1;
        sa[k].arr[0] = 0;
        sa[k].arr[1] = 0;
        sa[k].arr[sa[k].arr[0][0]] = v;
        `checkh(sa[0].arr[0], v);
        `checkh(sa[0].arr[1], 95'h0);
        sa[k].arr[1] = 0;
        sa[1].arr[1] = 0;
        sa[sa[k].arr[1][0]].arr[1] = v;
        `checkh(sa[0].arr[1], v);
        `checkh(sa[1].arr[1], 95'h0);
      end
      // In a class: a part of an element, a structure member, and through a handle
      begin
        Box b;
        bit [94:0] v;
        b = new;
        v = rnd();
        v[0] = 1'b1;
        b.write_part(v[93:0]);
        `checkh(b.a[0], {34'h0, v[93:0], 1'b0});
        `checkh(b.a[1], 129'h0);
        b.write_member(v);
        `checkh(b.s.arr[0], v);
        `checkh(b.s.arr[1], 95'h0);
        b.a[0] = 0;
        b.a[b.a[0][1]][94:1] = v[93:0];
        `checkh(b.a[0], {34'h0, v[93:0], 1'b0});
        `checkh(b.a[1], 129'h0);
      end
      // The index reads the array written through another handle to the same object
      begin
        Box c;
        Box c2;
        bit [127:0] v;
        c = new;
        c2 = c;
        v = {rnd(), 33'(rnd())};
        v[0] = 1'b1;
        c.a[0] = 0;
        c.a[1] = 0;
        c.a[c2.a[0][1]][128:1] = v;
        `checkh(c.a[0], {v, 1'b0});
        `checkh(c.a[1], 129'h0);
        c.a[0] = 0;
        c2.a[c.a[0][1]][128:1] = v;
        `checkh(c.a[0], {v, 1'b0});
        `checkh(c.a[1], 129'h0);
        c.a[0] = 0;
        c.write_from(c, v);
        `checkh(c.a[0], {v, 1'b0});
        `checkh(c.a[1], 129'h0);
      end
      // A public task
      begin
        bit [128:0] v;
        v = 129'({rnd(), rnd()});
        v[1] = 1'b1;
        parr2[0] = 0;
        parr2[1] = 0;
        write_public(v);
        `checkh(parr2[0], v);
        `checkh(parr2[1], 129'h0);
        v[0] = 1'b1;
        v[100] = 1'b1;
        parr2[0] = 0;
        write_public_part(v[127:0]);
        `checkh(parr2[0], {v[127:0], 1'b0});
        `checkh(parr2[1], 129'h0);
      end
      // The same code for two instances, reading the array of one through a hierarchical path
      begin
        bit [128:0] v;
        v = 129'({rnd(), rnd()});
        v[1] = 1'b1;
        src.a[0] = 0;
        src.a[1] = 0;
        dst.a[0] = 0;
        dst.a[1] = 0;
        src.v = v;
        dst.v = v;
        src.go = 1'b0;
        dst.go = 1'b0;
        #1;
        src.go = 1'b1;
        #1;
        `checkh(src.a[0], v);
        `checkh(src.a[1], 129'h0);
        dst.go = 1'b1;
        #1;
        `checkh(dst.a[1], v);
        `checkh(dst.a[0], 129'h0);
      end
      // The index reads the same array of another instance, which is not written
      begin
        bit [128:0] v;
        v = 129'({rnd(), rnd()});
        src.a[k] = {128'h0, 1'(i)};
        dst.a[src.a[k][0]] = v;
        `checkh(dst.a[i&1], v);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
