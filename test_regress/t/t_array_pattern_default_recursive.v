// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;

  typedef struct {
    int i;
    logic [7:0] b;
  } unpacked_t;

  typedef struct {
    int x;
    logic [3:0] y;
  } inner_t;

  typedef struct {
    inner_t in;
    int sub[2];
  } nested_t;

  typedef struct packed {
    int i;
    logic [7:0] b;
  } packed_t;

  int arr_default_scalar[4][4];
  int row[4];
  int arr_default_array[2][4];
  int arr_mixed_default[2][3];
  unpacked_t arr_default_ustruct[3];
  unpacked_t arr_default_ustruct_2d[2][3];
  unpacked_t ustruct;
  unpacked_t arr_default_ustruct_var[3];
  packed_t arr_default_pstruct[3];
  nested_t arr_nested[2];
  nested_t nested_scalar;
  unpacked_t arr_nested_default[3];

  initial begin
    arr_default_scalar = '{default: 0};
    foreach (arr_default_scalar[i, j]) begin
      if (arr_default_scalar[i][j] != 0) $stop;
    end

    row = '{1, 2, 3, 4};
    arr_default_array = '{default: row};
    foreach (arr_default_array[i, j]) begin
      if (arr_default_array[i][j] != row[j]) $stop;
    end

    arr_mixed_default = '{0: '{0: 1, default: 3}, default: '{default: 2}};
    if (arr_mixed_default[0][0] != 1) $stop;
    if (arr_mixed_default[0][1] != 3) $stop;
    if (arr_mixed_default[0][2] != 3) $stop;
    if (arr_mixed_default[1][0] != 2) $stop;
    if (arr_mixed_default[1][1] != 2) $stop;
    if (arr_mixed_default[1][2] != 2) $stop;

    arr_default_ustruct = '{default: '0};
    foreach (arr_default_ustruct[i]) begin
      if (arr_default_ustruct[i].i != 0) $stop;
      if (arr_default_ustruct[i].b != 0) $stop;
    end

    arr_default_ustruct_2d = '{default: '1};
    foreach (arr_default_ustruct_2d[i, j]) begin
      if (arr_default_ustruct_2d[i][j].i != -1) $stop;
      if (arr_default_ustruct_2d[i][j].b != 8'hff) $stop;
    end

    ustruct = '{i: 1, b: 8'h23};
    arr_default_ustruct_var = '{default: ustruct};
    foreach (arr_default_ustruct_var[i]) begin
      if (arr_default_ustruct_var[i].i != 1) $stop;
      if (arr_default_ustruct_var[i].b != 8'h23) $stop;
    end

    arr_default_pstruct = '{default: '0};
    foreach (arr_default_pstruct[i]) begin
      if (arr_default_pstruct[i].i != 0) $stop;
      if (arr_default_pstruct[i].b != 0) $stop;
    end

    // Nested unpacked aggregates must fill member-wise, not take the value whole
    nested_scalar = '{default: '1};
    if (nested_scalar.in.x != -1) $stop;
    if (nested_scalar.in.y != 4'hf) $stop;
    if (nested_scalar.sub[0] != -1) $stop;
    if (nested_scalar.sub[1] != -1) $stop;

    arr_nested = '{default: '1};
    foreach (arr_nested[i]) begin
      if (arr_nested[i].in.x != -1) $stop;
      if (arr_nested[i].in.y != 4'hf) $stop;
      if (arr_nested[i].sub[0] != -1) $stop;
      if (arr_nested[i].sub[1] != -1) $stop;
    end

    arr_nested_default = '{default: '{default: '1}};
    foreach (arr_nested_default[i]) begin
      if (arr_nested_default[i].i != -1) $stop;
      if (arr_nested_default[i].b != 8'hff) $stop;
    end

    // A default applies to every leaf element of nested packed arrays (issue #9331)
    begin
      typedef logic [4:0][30:0] row_t;
      typedef row_t [2:0] rows_t;
      typedef struct packed {
        row_t r;
        logic [6:0] b;
      } prow_t;
      rows_t rows;
      prow_t prow;
      rows = '{default: 4};
      prow = '{r: '{default: 4}, b: 7'd5};
      for (int i = 0; i < 3; ++i) begin
        for (int j = 0; j < 5; ++j) begin
          if (rows[i][j] != 31'd4) $stop;
        end
      end
      for (int j = 0; j < 5; ++j) begin
        if (prow.r[j] != 31'd4) $stop;
      end
      if (prow.b != 7'd5) $stop;
      // A default of the element's own packed array type is the whole element
      begin
        row_t row;
        row = {5{31'd9}};
        rows = '{default: row};
        for (int i = 0; i < 3; ++i) if (rows[i] != row) $stop;
      end
    end

    // A default or type key applies to the members of a nested packed structure and the
    // elements of a packed array that it does not match (IEEE 1800-2023 10.9.1, 10.9.2)
    begin
      typedef struct packed {
        logic [3:0] a;
        logic [3:0] b;
      } nib_t;
      typedef struct packed {
        nib_t x;
        logic [3:0] y;
      } pnest_t;
      logic [3:0] n4;
      pnest_t pnest;
      n4 = 4'h1;
      pnest = '{default: n4};
      `checkh(pnest, 12'h111);
      begin
        typedef struct packed {
          logic [1:0][3:0] m;
          nib_t [1:0] e;
        } parr_t;
        typedef nib_t [1:0] nibs_t;
        parr_t parr;
        nibs_t nibs;
        parr = '{default: n4};
        `checkh(parr, 24'h111111);
        nibs = '{default: n4};
        `checkh(nibs, 16'h1111);
      end
      begin
        typedef struct packed {byte z;} pbyte_t;
        typedef struct packed {
          pbyte_t n;
          byte y;
        } pkey_t;
        pkey_t pkey;
        pkey = '{byte: 8'h80, default: 0};
        `checkh(pkey, 16'h8080);
      end
      // A value of the member's own type is the whole member, a value of another type is not
      begin
        typedef struct packed {
          nib_t x;
          nib_t y;
        } pnest2_t;
        typedef struct packed {
          byte a;
          byte b;
        } other_t;
        typedef struct packed {
          logic [15:0] a;
          logic [15:0] b;
        } wide_t;
        typedef struct packed {wide_t x;} wnest_t;
        typedef struct packed {
          logic [2:1][3:0] r;
          logic [7:0] y;
        } prange_t;
        pnest2_t pnest2;
        wnest_t wnest;
        prange_t prange;
        logic [1:0][3:0] d;
        pnest2 = '{default: nib_t'(8'h12)};
        `checkh(pnest2, 16'h1212);
        wnest = '{default: other_t'{8'h1, 8'h2}};
        `checkh(wnest, 32'h01020102);
        pnest2 = '{default: nib_t'{4'h1, 4'h2}};
        `checkh(pnest2, 16'h1212);
        begin
          nib_t nibs[2];
          nibs = '{default: nib_t'{4'h5, 4'h6}};
          `checkh(nibs[0], 8'h56);
          `checkh(nibs[1], 8'h56);
        end
        d = 8'h12;
        // Each element of the array of other bounds takes the value truncated
        // verilator lint_off WIDTHTRUNC
        prange = '{default: d};
        // verilator lint_on WIDTHTRUNC
        `checkh(prange, 16'h2212);
      end
      // A one-dimensional packed array of bits is a simple bit vector; a packed array of
      // one-bit vectors is not
      begin
        typedef bit bit1_t;
        typedef struct packed {
          bit1_t [3:0] v;
          logic [3:0] y;
        } pvec_t;
        pvec_t pvec;
        logic [1:0][2:0][0:0] single;
        pvec = '{default: 4'h3};
        `checkh(pvec, 8'h33);
        single = '{default: 1'b1};
        `checkh(single, 6'h3f);
        begin
          typedef enum bit {
            B_ZERO,
            B_ONE
          } b_t;
          b_t [2:0] benum[2];
          benum = '{default: B_ONE};
          `checkh(benum[0], 3'h7);
          `checkh(benum[1], 3'h7);
        end
      end
      // A data type key that matches no part of an array does not apply inside it
      begin
        typedef struct packed {
          logic [3:0][7:0] data;
          logic valid;
        } pkt_t;
        pkt_t pkt;
        pkt = '{default: '0, logic: 1'b1};
        `checkh(pkt, 33'h1);
      end
      // A data type key matching no part of an unpacked array member does not apply in it
      begin
        typedef struct {
          int a[2];
          real r;
        } ukey_t;
        ukey_t ukey;
        ukey = '{real: 1.5, default: 7};
        `checkh(ukey.a[0], 7);
        `checkh(ukey.a[1], 7);
        if (ukey.r != 1.5) `stop;
      end
      // Data type keys alone apply to the members of nested structures
      begin
        typedef struct packed {
          struct packed {
            byte a;
            byte b;
          } x;
          shortint y;
        } pkeys_t;
        typedef struct {
          struct {int a;} n;
          int b;
        } ukeys_t;
        pkeys_t pkeys;
        ukeys_t ukeys;
        pkeys = '{byte: 8'h3, shortint: 16'h9};
        `checkh(pkeys, 32'h03030009);
        ukeys = '{int: 5};
        `checkh(ukeys.n.a, 5);
        `checkh(ukeys.b, 5);
      end
      // Zero or a fill literal sets every bit of a packed member, enum members included
      begin
        typedef enum logic [1:0] {
          E_A,
          E_B
        } e_t;
        typedef struct packed {
          logic [3:0] hi;
          e_t e;
        } pe_t;
        typedef struct {
          pe_t p;
          int x;
        } upe_t;
        typedef struct packed {
          pe_t p;
          logic [2:0] x;
        } ppe_t;
        upe_t upe;
        ppe_t ppe;
        upe = '{default: '1};
        `checkh(upe.p, 6'h3f);
        `checkh(upe.x, -1);
        upe = '{default: 0};
        `checkh(upe.p, 6'h0);
        `checkh(upe.x, 0);
        ppe = '{default: '1};
        `checkh(ppe, 9'h1ff);
      end
      // A typedef name as a data type key stays a type key inside a nested member
      begin
        typedef bit [6:0] u7_t;
        typedef struct packed {
          struct packed {
            u7_t data;
            bit u7_t;
          } s;
        } pname_t;
        pname_t pname;
        pname = '{u7_t: 7'h13, default: 0};
        `checkh(pname, 8'h26);
      end
      // A non-integral default applies to the members of a nested unpacked structure
      begin
        typedef struct {
          struct {
            real a;
            real b;
          } s;
          real c;
        } ureal_t;
        ureal_t ureal;
        ureal = '{default: 1.5};
        if (ureal.s.a != 1.5 || ureal.s.b != 1.5 || ureal.c != 1.5) `stop;
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
