// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Banks of decoded single-bit always_ff processes, each compared every cycle
// with a serial model of the same nonblocking updates (IEEE 1800-2023 10.4.2)

module tracker #(
    parameter int W = 7
) (
    input clk,
    input rst_n,
    input soft_clr,
    input clr_v,
    input [W-1:0] clr_id,
    input alt_v,
    input alt_sel,
    input [W-1:0] alt_id,
    input set_v,
    input [W-1:0] set_id,
    input din,
    input pclr,
    input pmask,
    input pset,
    input [W-1:0] pid,
    input [W-1:0] pid2,
    output logic [(1<<W)-1:0] bm,
    output logic [(1<<W)-1:0] pend
);  /*verilator hier_block*/
  for (genvar j = 0; j < (1 << W); ++j) begin : g_lane
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        bm[j] <= 1'b0;
        pend[j] <= 1'b0;
      end
      else if (soft_clr) begin
        bm[j] <= 1'b0;
        pend[j] <= 1'b0;
      end
      else begin
        if ((clr_v && clr_id == j) || (alt_v && alt_id == j && alt_sel)) bm[j] <= 1'b0;
        else if (set_v && set_id == j) bm[j] <= din;
        if (pclr && pid == j && !pmask) pend[j] <= 1'b0;
        else if (pset && pid2 == j) pend[j] <= 1'b1;
      end
    end
  end
endmodule

module t (
    input clk
);

  localparam int W = 7;
  localparam int N = 1 << W;
  localparam int MW = 8;
  localparam int M = 1 << MW;

  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  logic rst_n = 1'b0;

  wire soft_clr = cyc % 37 == 5;
  wire clr_v = crc[0];
  wire [W-1:0] clr_id = crc[7:1];
  wire alt_v = crc[8];
  wire alt_sel = crc[9];
  wire [W-1:0] alt_id = crc[10] ? clr_id : crc[17:11];
  wire set_v = crc[18] | crc[19];
  wire [W-1:0] set_id = crc[20] ? clr_id : crc[27:21];
  wire din = crc[28];
  wire pclr = crc[29];
  wire pmask = crc[30];
  wire pset = crc[31] | crc[32];
  wire [W-1:0] pid = crc[39:33];
  wire [W-1:0] pid2 = crc[40] ? pid : crc[47:41];

  logic [N-1:0] bm;
  logic [N-1:0] pend;
  tracker #(.W(W)) u_tracker (.*);

  // Serial model of the tracker
  logic [N-1:0] ref_bm;
  logic [N-1:0] ref_pend;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ref_bm <= '0;
      ref_pend <= '0;
    end
    else if (soft_clr) begin
      ref_bm <= '0;
      ref_pend <= '0;
    end
    else begin
      logic [N-1:0] next_bm;
      logic [N-1:0] next_pend;
      next_bm = ref_bm;
      if (set_v) next_bm[set_id] = din;
      if (alt_v && alt_sel) next_bm[alt_id] = 1'b0;
      if (clr_v) next_bm[clr_id] = 1'b0;
      ref_bm <= next_bm;
      next_pend = ref_pend;
      if (pset) next_pend[pid2] = 1'b1;
      if (pclr && !pmask) next_pend[pid] = 1'b0;
      ref_pend <= next_pend;
    end
  end

  // Synchronous reset only, with the index sliced from a wider signal
  wire srst = cyc < 3 || cyc == 90;
  wire [MW+3:0] wid = crc[63:52];
  wire wen = crc[51];
  wire wval = crc[50];
  logic [M-1:0] vec;
  for (genvar j = 0; j < M; ++j) begin : g_vec
    always_ff @(posedge clk) begin
      if (srst) vec[j] <= 1'b0;
      else if (wen && wid[MW+1:2] == j) vec[j] <= wval;
    end
  end

  logic [M-1:0] ref_vec;
  always_ff @(posedge clk) begin
    if (srst) ref_vec <= '0;
    else if (wen) ref_vec[wid[MW+1:2]] <= wval;
  end

  int bm_busy = 0;
  int pend_busy = 0;
  int vec_busy = 0;
  int collisions = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    rst_n <= !(cyc < 2 || cyc == 60);
    `checkh(bm, ref_bm);
    `checkh(pend, ref_pend);
    `checkh(vec, ref_vec);
    assert (bm == ref_bm && pend == ref_pend && vec == ref_vec);
    if ($countones(bm) > 4)++bm_busy;
    if ($countones(pend) > 4)++pend_busy;
    if ($countones(vec) > 4)++vec_busy;
    if (set_v && clr_v && set_id == clr_id)++collisions;
    if (cyc == 400) begin
      `checkd(bm_busy > 100, 1'b1);
      `checkd(pend_busy > 100, 1'b1);
      `checkd(vec_busy > 100, 1'b1);
      `checkd(collisions > 10, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
