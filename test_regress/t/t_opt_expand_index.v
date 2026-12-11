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

typedef bit [128:0] wide_t;
typedef struct {
  bit [7:0] k;
  wide_t arr[2];
} holder_t;
typedef wide_t rows_t[0:1][2];
// A type whose members share their types at every level, of an argument that is not written
typedef union packed {
  bit [3:0] a;
  bit [3:0] b;
} dag0_t;
typedef union packed {
  dag0_t a;
  dag0_t b;
} dag1_t;
typedef union packed {
  dag1_t a;
  dag1_t b;
} dag2_t;
typedef union packed {
  dag2_t a;
  dag2_t b;
} dag3_t;
typedef union packed {
  dag3_t a;
  dag3_t b;
} dag4_t;
typedef union packed {
  dag4_t a;
  dag4_t b;
} dag5_t;
typedef union packed {
  dag5_t a;
  dag5_t b;
} dag6_t;
typedef union packed {
  dag6_t a;
  dag6_t b;
} dag7_t;
typedef union packed {
  dag7_t a;
  dag7_t b;
} dag8_t;
typedef union packed {
  dag8_t a;
  dag8_t b;
} dag9_t;
typedef union packed {
  dag9_t a;
  dag9_t b;
} dag10_t;
typedef union packed {
  dag10_t a;
  dag10_t b;
} dag11_t;
typedef union packed {
  dag11_t a;
  dag11_t b;
} dag12_t;
typedef union packed {
  dag12_t a;
  dag12_t b;
} dag13_t;
typedef union packed {
  dag13_t a;
  dag13_t b;
} dag14_t;
typedef union packed {
  dag14_t a;
  dag14_t b;
} dag15_t;
typedef union packed {
  dag15_t a;
  dag15_t b;
} dag16_t;
typedef union packed {
  dag16_t a;
  dag16_t b;
} dag17_t;
typedef union packed {
  dag17_t a;
  dag17_t b;
} dag18_t;
typedef union packed {
  dag18_t a;
  dag18_t b;
} dag19_t;
typedef union packed {
  dag19_t a;
  dag19_t b;
} dag20_t;
typedef union packed {
  dag20_t a;
  dag20_t b;
} dag21_t;
typedef union packed {
  dag21_t a;
  dag21_t b;
} dag22_t;
typedef union packed {
  dag22_t a;
  dag22_t b;
} dag23_t;
typedef union packed {
  dag23_t a;
  dag23_t b;
} dag24_t;
typedef union packed {
  dag24_t a;
  dag24_t b;
} dag25_t;
typedef union packed {
  dag25_t a;
  dag25_t b;
} dag26_t;
typedef union packed {
  dag26_t a;
  dag26_t b;
} dag27_t;
typedef union packed {
  dag27_t a;
  dag27_t b;
} dag28_t;
typedef union packed {
  dag28_t a;
  dag28_t b;
} dag29_t;
typedef union packed {
  dag29_t a;
  dag29_t b;
} dag30_t;
typedef union packed {
  dag30_t a;
  dag30_t b;
} dag31_t;
typedef union packed {
  dag31_t a;
  dag31_t b;
} dag32_t;
typedef union packed {
  dag32_t a;
  dag32_t b;
} dag33_t;
typedef union packed {
  dag33_t a;
  dag33_t b;
} dag34_t;
typedef union packed {
  dag34_t a;
  dag34_t b;
} dag35_t;
typedef union packed {
  dag35_t a;
  dag35_t b;
} dag36_t;
typedef union packed {
  dag36_t a;
  dag36_t b;
} dag37_t;
typedef union packed {
  dag37_t a;
  dag37_t b;
} dag38_t;
typedef union packed {
  dag38_t a;
  dag38_t b;
} dag39_t;
typedef union packed {
  dag39_t a;
  dag39_t b;
} dag40_t;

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
  function automatic void write_ref(ref wide_t r[2], input wide_t v);
    r[a[0][1]] = v;
  endfunction
  function automatic void write_cref(const ref wide_t r[2], input wide_t v);
    a[r[0][1]] = v;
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

  // 'ref' arguments, which may be the same storage as another argument of the same or a
  // containing type
  task automatic write_refs(ref wide_t dst[2], const ref wide_t src[2], input wide_t v);
    /* verilator no_inline_task */
    dst[src[0][1]] = v;
  endtask

  task automatic write_ref_part(ref wide_t dst[2], const ref wide_t src[2], input bit [127:0] v);
    /* verilator no_inline_task */
    dst[src[0][1]][128:1] = v;
  endtask

  task automatic write_ref_member(ref wide_t dst[2], const ref holder_t h, input wide_t v);
    /* verilator no_inline_task */
    dst[h.arr[0][1]] = v;
  endtask

  task automatic write_ref_elems(ref wide_t dst[2], const ref holder_t hs[2], input wide_t v);
    /* verilator no_inline_task */
    dst[hs[0].arr[0][1]] = v;
  endtask

  task automatic write_ref_row(ref wide_t row[2], const ref rows_t m, input wide_t v);
    /* verilator no_inline_task */
    row[m[0][0][1]] = v;
  endtask

  task automatic write_ref_rows(ref rows_t m, const ref wide_t row[2], input wide_t v);
    /* verilator no_inline_task */
    m[0][row[0][1]] = v;
  endtask

  task automatic write_ref_bounds(ref wide_t dst[2:3], const ref wide_t src[2:3], input wide_t v);
    /* verilator no_inline_task */
    dst[2+src[2][1]] = v;
  endtask

  // Arguments of unrelated types cannot be the same storage
  task automatic write_ref_dag(ref wide_t dst[2], const ref dag40_t src, input wide_t v);
    /* verilator no_inline_task */
    dst[src[1]] = v;
  endtask

  task automatic write_ref_other(ref wide_t dst[2], const ref bit [64:0] src[2], input wide_t v);
    /* verilator no_inline_task */
    dst[src[0][1]] = v;
  endtask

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
      // The index reads a 'ref' argument that may be the array written
      begin
        wide_t m[2];
        bit [64:0] n[2];
        holder_t h;
        holder_t hs[2];
        wide_t mb[2:3];
        dag40_t d;
        rows_t r;
        wide_t v;
        Box c;
        c = new;
        v = 129'({rnd(), rnd()});
        v[1] = 1'b1;
        m[0] = 0;
        m[1] = 0;
        write_refs(m, m, v);
        `checkh(m[0], v);
        `checkh(m[1], 129'h0);
        v[0] = 1'b1;
        v[100] = 1'b1;
        m[0] = 0;
        write_ref_part(m, m, v[127:0]);
        `checkh(m[0], {v[127:0], 1'b0});
        `checkh(m[1], 129'h0);
        h.arr[0] = 0;
        h.arr[1] = 0;
        write_ref_member(h.arr, h, v);
        `checkh(h.arr[0], v);
        `checkh(h.arr[1], 129'h0);
        hs[0].arr[0] = 0;
        hs[0].arr[1] = 0;
        write_ref_elems(hs[0].arr, hs, v);
        `checkh(hs[0].arr[0], v);
        `checkh(hs[0].arr[1], 129'h0);
        r[0][0] = 0;
        r[0][1] = 0;
        write_ref_row(r[0], r, v);
        `checkh(r[0][0], v);
        `checkh(r[0][1], 129'h0);
        r[0][0] = 0;
        write_ref_rows(r, r[0], v);
        `checkh(r[0][0], v);
        `checkh(r[0][1], 129'h0);
        c.a[0] = 0;
        c.a[1] = 0;
        c.write_ref(c.a, v);
        `checkh(c.a[0], v);
        `checkh(c.a[1], 129'h0);
        c.a[0] = 0;
        c.write_cref(c.a, v);
        `checkh(c.a[0], v);
        `checkh(c.a[1], 129'h0);
        mb[2] = 0;
        mb[3] = 0;
        write_ref_bounds(mb, mb, v);
        `checkh(mb[2], v);
        `checkh(mb[3], 129'h0);
        m[0] = 0;
        m[1] = 0;
        d = '0;
        d[1] = 1'b1;
        write_ref_dag(m, d, v);
        `checkh(m[1], v);
        `checkh(m[0], 129'h0);
        m[0] = 0;
        n[0] = 65'h2;
        write_ref_other(m, n, v);
        `checkh(m[1], v);
        `checkh(m[0], 129'h0);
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
