// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // A part of an element written that writing may insert is assigned a value, and selected at a
  // position, read before the element is inserted (IEEE 1800-2023 10.4.1)
  initial begin
    bit [98:0] wide[int];
    bit [6:0] narrow[int];
    bit [14:0] wild[*];
    bit [14:0] q[$];
    bit [6:0] pos[int];
    wide[5][6:0] = 7'(wide.num() + 3);
    `checkd(wide.num(), 1);
    `checkd(wide[5][6:0], 3);
    narrow[5][3:0] = 4'(narrow.num() + 1);
    `checkd(narrow[5], 1);
    wild[2][6:0] = 7'(wild.num() + 5);
    `checkd(wild[2], 5);
    q.push_back(15'h0);
    q[q.size()][6:0] = 7'(q.size());
    `checkd(q.size(), 2);
    `checkd(q[1], 1);
    pos[5][pos.num()] = 1'b1;
    `checkd(pos[5], 1);
  end

  // Also a part of an element of an unpacked array or a member of an unpacked structure in the
  // element, and parts of ascending and non-zero based ranges
  initial begin
    typedef struct {bit [6:0] f;} us_t;
    bit [6:0] ua[int][2];
    us_t sa[int];
    // verilator lint_off ASCRANGE
    bit [7:21] asc[int];
    // verilator lint_on ASCRANGE
    bit [19:5] nz[int];
    ua[5][1][3:1] = 3'(ua.num() + 5);
    `checkd(ua[5][1], 10);
    sa[5].f[3:1] = 3'(sa.num() + 5);
    `checkd(sa[5].f, 10);
    // Parts that may be partly out of range, which some forms copy the element of, reached twice
    // verilator lint_off SIDEEFFECT
    asc[2][asc.num()+8+:4] = 4'(asc.num() + 9);
    `checkd(asc[2][8:11], 9);
    `checkd(asc[2][12:15], 0);
    nz[3][nz.num()+9+:3] = 3'(nz.num() + 6);
    // verilator lint_on SIDEEFFECT
    `checkd(nz[3][11:9], 6);
    `checkd(nz[3][12], 0);
  end

  // Also a part of a member of a packed structure, and a key selecting from an element inserted
  initial begin
    typedef struct packed {
      bit [2:0] tag;
      bit [14:0] bits;
    } st_t;
    st_t st[int];
    bit [1:0] nested[int][int];
    // A part that may be partly out of range, as above
    // verilator lint_off SIDEEFFECT
    st[6].bits[st.num()+13+:4] = 4'(st.num() + 3);
    // verilator lint_on SIDEEFFECT
    `checkd(st[6].bits, 15'h6000);
    nested[1][0] = 2'b0;
    nested[3][nested.num()][0] = 1'b1;
    `checkd(nested[3].exists(1), 1);
    `checkd(nested[3].exists(2), 0);
  end

  // Also where the value and the position read the array through another handle
  class Holder;
    bit [6:0] c[int];
  endclass
  initial begin
    Holder x;
    Holder y;
    x = new;
    y = x;
    x.c[1] = 7'h0;
    x.c[2] = 7'h0;
    // A part that may be partly out of range, as above
    // verilator lint_off SIDEEFFECT
    x.c[8][3'(y.c.num())+:3] = 3'(y.c.num() + 2);
    // verilator lint_on SIDEEFFECT
    `checkd(x.c[8], 7'h10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
