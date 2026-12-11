// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  cyc=%0d got='h%x exp='h%x\n", `__FILE__,`__LINE__, cyc, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// Values read from forced signals through force, release, re-force, partial and bit forces,
// on narrow, wide, ascending, offset and unpacked signals, with constant and changing right-hand
// sides. Forcing parts of variables (unpacked array elements and their bit ranges) is an
// extension of IEEE 1800-2023 10.6.2, which allows only nets and constant selects of vector nets.
module t (
    input clk
);
  integer cyc = 0;

  // Nets, so a release shows the driver again at once
  wire [7:0] a = 8'(cyc) ^ 8'h3c;
  wire [99:0] w = {36'(cyc) * 36'h3_0000_0007, 64'(cyc) ^ 64'h0123_4567_89ab_cdef};
  wire [159:0] v = {
    32'(cyc) * 32'h0101_0101,
    64'(cyc) ^ 64'hfedc_ba98_7654_3210,
    32'(cyc) + 32'h1357_9bdf,
    32'(cyc) ^ 32'h5a5a_a5a5
  };
  wire [7:0] fa  /*verilator forceable*/ = 8'(cyc) ^ 8'ha5;
  // verilator lint_off ASCRANGE
  wire [0:39] asc = {8'(cyc), 32'(cyc) * 32'h0001_0003};  // Ascending range
  // verilator lint_on ASCRANGE
  wire [47:8] off = {8'(cyc) ^ 8'h5a, 32'(cyc) + 32'h0204_0608};  // Offset range
  // A variable array, written every cycle, so a release takes the next write
  logic [7:0] arr[4];
  always @(posedge clk) for (int i = 0; i < 4; ++i) arr[i] <= 8'(cyc + i) ^ 8'h96;

  // Right-hand sides that change every cycle
  logic [63:0] vsrc64;
  logic [95:0] vsrc96;
  logic [99:0] wsrc;
  always @(posedge clk) begin
    vsrc64 <= {2{32'(cyc) * 32'h0003_0005}};
    vsrc96 <= {3{32'(cyc) ^ 32'hc3c3_3c3c}};
    wsrc <= {4'(cyc), {3{32'(cyc) + 32'h1111_1111}}};
  end

  // Continuous readers
  wire [7:0] a_r = a;
  wire [99:0] w_r = w;
  wire [55:0] w_sel = w[95:40];
  wire [159:0] v_r = v;
  wire [55:0] v_sel = v[95:40];
  wire [63:0] v_hi = v[127:64];
  wire [32:0] v_dyn = v[{1'b0, cyc[6:0]}+:33];  // Changing index
  wire [7:0] arr1_r = arr[1];
  wire [7:0] arr2_r = arr[2];
  wire [7:0] fa_r = fa;
  // verilator lint_off ASCRANGE
  wire [0:39] asc_r = asc;
  // verilator lint_on ASCRANGE
  wire [15:0] asc_sel = asc[4:19];
  wire [47:8] off_r = off;
  wire [18:0] off_sel = off[30:12];

  // Model of the active forces: mask and value per signal
  logic [7:0] fm_a = '0, fv_a;
  logic [99:0] fm_w = '0, fv_w;
  logic [159:0] fm_v = '0, fv_v;
  logic [7:0] fm_arr1 = '0, fv_arr1, fm_arr2 = '0, fv_arr2;
  logic [7:0] fm_fa = '0, fv_fa;
  // verilator lint_off ASCRANGE
  logic [0:39] fm_asc = '0, fv_asc;
  // verilator lint_on ASCRANGE
  logic [47:8] fm_off = '0, fv_off;
  bit v_var64, v_var96, w_var;  // Forced from a changing right-hand side

  function automatic logic [7:0] arrDrv(integer i);
    return 8'(cyc - 1 + i) ^ 8'h96;  // Written at the previous edge
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    case (cyc)
      // Narrow: whole, part and bit forces, partial releases, re-force
      1: begin
        force a = 8'hff;
        fm_a = '1;
        fv_a = 8'hff;
      end
      2: begin
        release a;
        fm_a = '0;
      end
      3: begin
        force a[5:2] = 4'h0;
        fm_a = 8'h3c;
        fv_a = 8'h00;
      end
      4: begin
        release a[5:2];
        fm_a = '0;
      end
      5: begin
        force a[3] = 1'b1;
        fm_a = 8'h08;
        fv_a = 8'h08;
      end
      6: begin
        release a[3];
        fm_a = '0;
      end
      7: begin
        force a = 8'h12;
        fm_a = '1;
        fv_a = 8'h12;
      end
      8: begin
        release a[3:0];
        fm_a = 8'hf0;
      end
      9: begin
        release a[7:4];
        fm_a = '0;
      end
      10: begin
        force a[7:4] = 4'h3;
        fm_a = 8'hf0;
        fv_a = 8'h30;
      end
      11: begin
        release a;
        fm_a = '0;
      end
      12: begin
        force a = 8'h21;
        fm_a = '1;
        fv_a = 8'h21;
      end
      13: begin
        force a = 8'h43;
        fv_a = 8'h43;
      end
      14: begin
        force a[1:0] = 2'b10;
        fv_a = 8'h42;
      end
      15: begin
        release a;
        fm_a = '0;
      end
      // Wide
      16: begin
        force w[60:10] = '1;
        fm_w = {39'b0, {51{1'b1}}, 10'b0};
        fv_w = fm_w;
      end
      17: begin
        release w;
        fm_w = '0;
      end
      18: begin
        force w = '0;
        fm_w = '1;
        fv_w = '0;
      end
      19: begin
        release w[50:0];
        fm_w[50:0] = '0;
      end
      20: begin
        release w[99:51];
        fm_w = '0;
      end
      // Unpacked elements, element bit ranges, release of an element in pieces
      21: begin
        force arr[1] = 8'h44;
        fm_arr1 = '1;
        fv_arr1 = 8'h44;
      end
      22: begin
        release arr[1];
        fm_arr1 = '0;
      end
      23: begin
        force arr[1][3:0] = 4'h5;
        fm_arr1 = 8'h0f;
        fv_arr1 = 8'h05;
      end
      24: begin
        release arr[1][3:0];
        fm_arr1 = '0;
      end
      25: begin
        force arr[1][3:0] = 4'h5;
        fm_arr1 = 8'h0f;
        fv_arr1 = 8'h05;
      end
      26: begin
        release arr[1];
        fm_arr1 = '0;
      end
      27: begin
        force arr[1][7:4] = 4'h6;
        force arr[1][3:0] = 4'h9;
        fm_arr1 = '1;
        fv_arr1 = 8'h69;
      end
      28: begin
        release arr[1][7:4];
        fm_arr1 = 8'h0f;
      end
      29: begin
        release arr[1][3:0];
        fm_arr1 = '0;
      end
      30: begin
        force arr[2][7] = 1'b1;
        fm_arr2 = 8'h80;
        fv_arr2 = 8'h80;
      end
      31: begin
        release arr[2];
        fm_arr2 = '0;
      end
      // Externally forceable
      32: begin
        force fa = 8'h77;
        fm_fa = '1;
        fv_fa = 8'h77;
      end
      33: begin
        release fa;
        fm_fa = '0;
      end
      // Wide right-hand sides, word-aligned or not
      34: begin
        force v = 160'h0123_4567_89ab_cdef_0f1e_2d3c_4b5a_6978_8796_a5b4;
        fm_v = '1;
        fv_v = 160'h0123_4567_89ab_cdef_0f1e_2d3c_4b5a_6978_8796_a5b4;
      end
      35: begin
        release v;
        fm_v = '0;
      end
      36: begin
        force v[159:32] = 128'hdead_beef_cafe_f00d_0bad_c0de_1234_5678;
        fm_v = {{128{1'b1}}, 32'b0};
        fv_v = {128'hdead_beef_cafe_f00d_0bad_c0de_1234_5678, 32'b0};
      end
      37: begin
        release v;
        fm_v = '0;
      end
      38: begin
        force v[111:16] = 96'h0f0f_f0f0_3333_cccc_5555_aaaa;
        fm_v = {48'b0, {96{1'b1}}, 16'b0};
        fv_v = {48'b0, 96'h0f0f_f0f0_3333_cccc_5555_aaaa, 16'b0};
      end
      39: begin
        release v[111:16];
        fm_v = '0;
      end
      40: begin
        force v[127:64] = vsrc64;
        fm_v[127:64] = '1;
        v_var64 = 1'b1;
      end
      41: begin
        force v[95:0] = vsrc96;
        fm_v[95:0] = '1;
        v_var96 = 1'b1;
      end
      42: begin
        release v;
        fm_v = '0;
        v_var64 = 1'b0;
        v_var96 = 1'b0;
      end
      43: begin
        force w = wsrc;
        fm_w = '1;
        w_var = 1'b1;
      end
      44: begin
        release w;
        fm_w = '0;
        w_var = 1'b0;
      end
      45: begin
        force asc[4:19] = 16'hbeef;
        fm_asc[4:19] = '1;
        fv_asc[4:19] = 16'hbeef;
        force off[30:12] = 19'h5_a5a5;
        fm_off[30:12] = '1;
        fv_off[30:12] = 19'h5_a5a5;
      end
      46: begin
        release asc[10:13];
        fm_asc[10:13] = '0;
        release off[20:16];
        fm_off[20:16] = '0;
      end
      47: begin
        release asc;
        fm_asc = '0;
        release off;
        fm_off = '0;
      end
      52: begin
        $write("*-* All Finished *-*\n");
        $finish;
      end
      default: ;
    endcase
  end

  // Check every reader, continuous and procedural, against the model each cycle
  always @(negedge clk) begin
    automatic logic [7:0] expA, expFa, expArr1, expArr2;
    automatic logic [99:0] expW;
    automatic logic [159:0] expV;
    // verilator lint_off ASCRANGE
    automatic logic [0:39] expAsc;
    // verilator lint_on ASCRANGE
    automatic logic [47:8] expOff;
    automatic int vIdx = cyc % 128;
    automatic int wIdx = cyc % 61;
    if (v_var64) fv_v[127:64] = vsrc64;
    if (v_var96) fv_v[95:0] = vsrc96;
    if (w_var) fv_w = wsrc;
    expA = ((8'(cyc) ^ 8'h3c) & ~fm_a) | (fv_a & fm_a);
    expW = ({36'(cyc) * 36'h3_0000_0007, 64'(cyc) ^ 64'h0123_4567_89ab_cdef} & ~fm_w)
           | (fv_w & fm_w);
    expV = ({32'(cyc) * 32'h0101_0101, 64'(cyc) ^ 64'hfedc_ba98_7654_3210,
             32'(cyc) + 32'h1357_9bdf, 32'(cyc) ^ 32'h5a5a_a5a5} & ~fm_v) | (fv_v & fm_v);
    expArr1 = (arrDrv(1) & ~fm_arr1) | (fv_arr1 & fm_arr1);
    expArr2 = (arrDrv(2) & ~fm_arr2) | (fv_arr2 & fm_arr2);
    expFa = ((8'(cyc) ^ 8'ha5) & ~fm_fa) | (fv_fa & fm_fa);
    expAsc = ({8'(cyc), 32'(cyc) * 32'h0001_0003} & ~fm_asc) | (fv_asc & fm_asc);
    expOff = ({8'(cyc) ^ 8'h5a, 32'(cyc) + 32'h0204_0608} & ~fm_off) | (fv_off & fm_off);
    if (cyc > 0) begin
      `checkh(a, expA);
      `checkh(a_r, expA);
      `checkh(a[5:2], expA[5:2]);
      `checkh(w, expW);
      `checkh(w_r, expW);
      `checkh(w_sel, expW[95:40]);
      `checkh(w[63:32], expW[63:32]);
      `checkh(v, expV);
      `checkh(v_r, expV);
      `checkh(v_sel, expV[95:40]);
      `checkh(v_hi, expV[127:64]);
      `checkh(v[159:96], expV[159:96]);
      `checkh(v[vIdx+:33], expV[vIdx+:33]);
      `checkh(v_dyn, expV[vIdx+:33]);
      `checkh(w[wIdx+:40], expW[wIdx+:40]);
      `checkh(arr[1], expArr1);
      `checkh(arr1_r, expArr1);
      `checkh(arr[2], expArr2);
      `checkh(arr2_r, expArr2);
      `checkh(fa, expFa);
      `checkh(fa_r, expFa);
      `checkh(asc, expAsc);
      `checkh(asc_r, expAsc);
      `checkh(asc_sel, expAsc[4:19]);
      `checkh(asc[8:15], expAsc[8:15]);
      `checkh(off, expOff);
      `checkh(off_r, expOff);
      `checkh(off_sel, expOff[30:12]);
      `checkh(off[43:20], expOff[43:20]);
    end
  end
endmodule
