// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reading one field of an element of a wide array copies only that element's bits: reading all
// bits below its end too gave the same values, but took far longer
module t;
  localparam realtime STEP = 1;

  // An array of 'N0' by 'N1' elements is far wider than 64 bits; one of 'N0' by 'N2'
  // has outer elements of fewer bits than that
  localparam int N0 = 5;
  localparam int N1 = 75;  // More than are unrolled, so 'i1' stays a variable
  localparam int N2 = 3;
  typedef struct packed {
    bit [8:0] fx;
    bit ff;
    bit [3:0] fs;
  } elem_t;
  elem_t [N0-1:0][N1-1:0] wide;
  elem_t [N0-1:0][N2-1:0] narrow;
  bit [8:0] wide_fx[N0][N1];
  bit wide_ff[N0][N1];
  bit [3:0] narrow_fs[N0][N2];
  int unsigned ofs;

  // The value of element 'i1' of 'i0'
  function automatic int unsigned mixed(int unsigned seed, int i0, int i1);
    int unsigned v = seed + 32'(i0) * 32'd7919 + 32'(i1) * 32'd104729;
    v ^= v >> 13;
    return v * 32'd2246822519;
  endfunction

  always_comb begin
    for (int i0 = 0; i0 < N0; ++i0) begin
      for (int i1 = 0; i1 < N1; ++i1) begin
        wide[i0][i1] = 14'(mixed(ofs, i0, i1) >> 9);
        wide_fx[i0][i1] = wide[i0][i1].fx;
        wide_ff[i0][i1] = wide[i0][i1].ff;
      end
    end
  end
  always_comb begin
    for (int i0 = 0; i0 < N0; ++i0) begin
      for (int i1 = 0; i1 < N2; ++i1) begin
        narrow[i0][i1] = 14'(mixed(~ofs, i0, i1) >> 9);
        narrow_fs[i0][i1] = narrow[i0][i1].fs;
      end
    end
  end

  // Takes more steps than any other initial block, so that all are done when this one ends the test
  initial begin
    for (int rep = 0; rep < 100; ++rep) begin
      int i0;
      int i1;
      bit [6:0] i1_wide;
      int unsigned bits;
      ofs = 32'(rep) * 32'd40503 + 32'd11;
      i0 = rep % (N0 + 2);
      i1 = (rep * 5) % (N1 + 4);
      i1_wide = 7'(rep * 3);
      #STEP;
      for (int i = 0; i < N0; ++i) begin
        for (int k = 0; k < N1; ++k) begin
          bits = mixed(ofs, i, k) >> 9;
          `checkh(wide_fx[i][k], bits[13:5]);
          `checkh(wide_ff[i][k], bits[4]);
        end
        for (int k = 0; k < N2; ++k) begin
          bits = mixed(~ofs, i, k) >> 9;
          `checkh(narrow_fs[i][k], bits[3:0]);
        end
      end
      // Out of range in some rounds, in either dimension
      bits = i0 < N0 && i1 < N1 ? mixed(ofs, i0, i1) >> 9 : 0;
      `checkh(wide[i0][i1].fx, bits[13:5]);
      bits = i0 < N0 && i1 < N2 ? mixed(~ofs, i0, i1) >> 9 : 0;
      `checkh(narrow[i0][i1].fs, bits[3:0]);
      // The same with 'i0' known when compiling, at an index wider than its range
      bits = 32'(i1_wide) < N1 ? mixed(ofs, N0 - 1, 32'(i1_wide)) >> 9 : 0;
      `checkh(wide[N0-1][i1_wide].fx, bits[13:5]);
      bits = 32'(i1_wide) < N2 ? mixed(~ofs, N0 - 1, 32'(i1_wide)) >> 9 : 0;
      `checkh(narrow[N0-1][i1_wide].fs, bits[3:0]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // A position given by an impure function at each evaluation reads where its last evaluation
  // says, out of range here
  bit [2:0][15:0] fdata;
  int unsigned fcalls;
  function automatic int unsigned fidx();
    ++fcalls;
    return fcalls % 2 == 1 ? 0 : 16;
  endfunction
  initial begin
    bit fy;
    fdata = '0;
    fdata[2][0] = 1'b1;
    fcalls = 0;
    fy = fdata[1][15 >= fidx() ? fidx() : 20];
    `checkh(fcalls, 2);
    `checkh(fy, 1'b0);
  end

  // Also where an evaluation within the position changes what its condition checked: a
  // function in an arm, a function in the condition, or an increment
  int unsigned six;
  function automatic bit sbump();
    six = 16;
    return 1'b1;
  endfunction
  function automatic int unsigned snext();
    six = 16;
    return 0;
  endfunction
  initial begin
    bit sy;
    #2;
    six = 0;
    sy = fdata[1][15 >= six ? (sbump() ? six : 0) : 20];
    `checkh(six, 16);
    `checkh(sy, 1'b0);
    six = 0;
    sy = fdata[1][15 >= snext() ? six : 20];
    `checkh(sy, 1'b0);
    six = 15;
    sy = fdata[1][15 >= six++ ? six : 20];
    `checkh(six, 16);
    `checkh(sy, 1'b0);
  end

  // A case expression at a position that is itself a part-select
  logic [9:0] cr4;
  logic [11:0] cr2;
  logic [4:0] ca2;
  logic cq;
  always_comb begin
    case (cr4[(4'(cr2[4'(ca2 % 5'd10) +: 3]) % 4'd12) +: 2])
      2'd3: cq = 1'b1;
      default: cq = 1'b0;
    endcase
  end
  initial begin
    int pos;
    for (int c = 0; c < 64; c++) begin
      cr4 = 10'(c * 613);
      cr2 = 12'(c * 1229);
      ca2 = 5'(c * 7);
      #STEP;
      pos = int'((cr2 >> (ca2 % 5'd10)) & 12'h7);
      `checkh(cq, ((cr4 >> pos) & 10'h3) == 10'h3);
    end
  end
endmodule
