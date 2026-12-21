// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each 32-bit lane of a packed bank is defined by a call of a pure function in a
// loop, and read only in its own lane after that, so a library with this
// combinational logic guards its combinational update. Another lane, a read
// before the call or of the old lane, a write of the bank after the call, a
// conditional call or a function that does not define every bit of its result
// keeps the guard off. Each real output keeps the caller from reusing the
// results. The libraries that keep state between evaluations (T_SELF) are only
// compiled.

package lane_pkg;
  function automatic [31:0] mix(input [31:0] seed, input [1023:0] data);
    mix[0] = seed[0] ^ seed[3] ^ data[59] ^ data[523] ^ data[734];
    mix[1] = seed[1] ^ seed[10] ^ data[106] ^ data[510] ^ data[953];
    mix[2] = seed[2] ^ seed[17] ^ data[231] ^ data[321] ^ data[761];
    mix[3] = seed[3] ^ seed[24] ^ data[504] ^ data[779] ^ data[960];
    mix[4] = seed[4] ^ seed[31] ^ data[26] ^ data[208] ^ data[510];
    mix[5] = seed[5] ^ seed[6] ^ data[443] ^ data[572] ^ data[835];
    mix[6] = seed[6] ^ seed[13] ^ data[326] ^ data[372] ^ data[797];
    mix[7] = seed[7] ^ seed[20] ^ data[147] ^ data[284] ^ data[911];
    mix[8] = seed[8] ^ seed[27] ^ data[3] ^ data[259] ^ data[270];
    mix[9] = seed[9] ^ seed[2] ^ data[10] ^ data[428] ^ data[441];
    mix[10] = seed[10] ^ seed[9] ^ data[339] ^ data[340] ^ data[592];
    mix[11] = seed[11] ^ seed[16] ^ data[407] ^ data[419] ^ data[642];
    mix[12] = seed[12] ^ seed[23] ^ data[372] ^ data[403] ^ data[784];
    mix[13] = seed[13] ^ seed[30] ^ data[44] ^ data[611] ^ data[739];
    mix[14] = seed[14] ^ seed[5] ^ data[298] ^ data[339] ^ data[849];
    mix[15] = seed[15] ^ seed[12] ^ data[133] ^ data[540] ^ data[679];
    mix[16] = seed[16] ^ seed[19] ^ data[6] ^ data[617] ^ data[692];
    mix[17] = seed[17] ^ seed[26] ^ data[135] ^ data[634] ^ data[727];
    mix[18] = seed[18] ^ seed[1] ^ data[626] ^ data[646] ^ data[984];
    mix[19] = seed[19] ^ seed[8] ^ data[378] ^ data[967] ^ data[985];
    mix[20] = seed[20] ^ seed[15] ^ data[116] ^ data[360] ^ data[524];
    mix[21] = seed[21] ^ seed[22] ^ data[46] ^ data[732] ^ data[827];
    mix[22] = seed[22] ^ seed[29] ^ data[37] ^ data[749] ^ data[857];
    mix[23] = seed[23] ^ seed[4] ^ data[18] ^ data[770] ^ data[927];
    mix[24] = seed[24] ^ seed[11] ^ data[95] ^ data[370] ^ data[402];
    mix[25] = seed[25] ^ seed[18] ^ data[243] ^ data[503] ^ data[946];
    mix[26] = seed[26] ^ seed[25] ^ data[513] ^ data[705] ^ data[726];
    mix[27] = seed[27] ^ seed[0] ^ data[221] ^ data[752] ^ data[947];
    mix[28] = seed[28] ^ seed[7] ^ data[75] ^ data[605] ^ data[886];
    mix[29] = seed[29] ^ seed[14] ^ data[186] ^ data[426] ^ data[697];
    mix[30] = seed[30] ^ seed[21] ^ data[303] ^ data[696] ^ data[742];
    mix[31] = seed[31] ^ seed[28] ^ data[188] ^ data[564] ^ data[639];
  endfunction
  function automatic [31:0] mix_part(input [31:0] seed, input [1023:0] data);
    mix_part[0] = seed[0] ^ seed[3] ^ data[363] ^ data[627] ^ data[648];
    mix_part[1] = seed[1] ^ seed[10] ^ data[160] ^ data[304] ^ data[633];
    mix_part[2] = seed[2] ^ seed[17] ^ data[99] ^ data[330] ^ data[990];
    mix_part[3] = seed[3] ^ seed[24] ^ data[65] ^ data[165] ^ data[831];
    mix_part[4] = seed[4] ^ seed[31] ^ data[486] ^ data[512] ^ data[704];
    mix_part[5] = seed[5] ^ seed[6] ^ data[298] ^ data[863] ^ data[933];
    mix_part[6] = seed[6] ^ seed[13] ^ data[67] ^ data[114] ^ data[1010];
    mix_part[7] = seed[7] ^ seed[20] ^ data[267] ^ data[424] ^ data[684];
    mix_part[8] = seed[8] ^ seed[27] ^ data[218] ^ data[271] ^ data[847];
    mix_part[9] = seed[9] ^ seed[2] ^ data[345] ^ data[763] ^ data[889];
    mix_part[10] = seed[10] ^ seed[9] ^ data[120] ^ data[305] ^ data[861];
    mix_part[11] = seed[11] ^ seed[16] ^ data[289] ^ data[603] ^ data[928];
    mix_part[12] = seed[12] ^ seed[23] ^ data[346] ^ data[928] ^ data[999];
    mix_part[13] = seed[13] ^ seed[30] ^ data[561] ^ data[650] ^ data[981];
    mix_part[14] = seed[14] ^ seed[5] ^ data[596] ^ data[826] ^ data[962];
    mix_part[15] = seed[15] ^ seed[12] ^ data[230] ^ data[300] ^ data[772];
    mix_part[16] = seed[16] ^ seed[19] ^ data[367] ^ data[693] ^ data[1022];
    mix_part[17] = seed[17] ^ seed[26] ^ data[182] ^ data[368] ^ data[1007];
    mix_part[18] = seed[18] ^ seed[1] ^ data[129] ^ data[557] ^ data[739];
    mix_part[19] = seed[19] ^ seed[8] ^ data[70] ^ data[626] ^ data[728];
    mix_part[20] = seed[20] ^ seed[15] ^ data[575] ^ data[744] ^ data[994];
    mix_part[21] = seed[21] ^ seed[22] ^ data[542] ^ data[601] ^ data[696];
    mix_part[22] = seed[22] ^ seed[29] ^ data[23] ^ data[365] ^ data[971];
    mix_part[23] = seed[23] ^ seed[4] ^ data[513] ^ data[560] ^ data[667];
    mix_part[24] = seed[24] ^ seed[11] ^ data[591] ^ data[730] ^ data[948];
    mix_part[25] = seed[25] ^ seed[18] ^ data[560] ^ data[707] ^ data[712];
    mix_part[26] = seed[26] ^ seed[25] ^ data[353] ^ data[716] ^ data[836];
    mix_part[27] = seed[27] ^ seed[0] ^ data[684] ^ data[746] ^ data[921];
    mix_part[28] = seed[28] ^ seed[7] ^ data[290] ^ data[340] ^ data[406];
    mix_part[29] = seed[29] ^ seed[14] ^ data[579] ^ data[741] ^ data[977];
    mix_part[30] = seed[30] ^ seed[21] ^ data[161] ^ data[351] ^ data[853];
  endfunction
  function automatic [31:0] mix_dup(input [31:0] seed, input [1023:0] data);
    mix_dup[0] = seed[0] ^ seed[3] ^ data[554] ^ data[619] ^ data[861];
    mix_dup[1] = seed[1] ^ seed[10] ^ data[56] ^ data[327] ^ data[400];
    mix_dup[2] = seed[2] ^ seed[17] ^ data[370] ^ data[448] ^ data[903];
    mix_dup[3] = seed[3] ^ seed[24] ^ data[85] ^ data[369] ^ data[965];
    mix_dup[4] = seed[4] ^ seed[31] ^ data[110] ^ data[339] ^ data[463];
    mix_dup[5] = seed[5] ^ seed[6] ^ data[226] ^ data[273] ^ data[649];
    mix_dup[5] = mix_dup[5] ^ data[5];
    mix_dup[6] = seed[6] ^ seed[13] ^ data[371] ^ data[396] ^ data[988];
    mix_dup[7] = seed[7] ^ seed[20] ^ data[73] ^ data[850] ^ data[952];
    mix_dup[8] = seed[8] ^ seed[27] ^ data[147] ^ data[719] ^ data[778];
    mix_dup[9] = seed[9] ^ seed[2] ^ data[418] ^ data[487] ^ data[765];
    mix_dup[10] = seed[10] ^ seed[9] ^ data[1] ^ data[717] ^ data[830];
    mix_dup[11] = seed[11] ^ seed[16] ^ data[235] ^ data[570] ^ data[839];
    mix_dup[12] = seed[12] ^ seed[23] ^ data[73] ^ data[617] ^ data[765];
    mix_dup[13] = seed[13] ^ seed[30] ^ data[194] ^ data[604] ^ data[695];
    mix_dup[14] = seed[14] ^ seed[5] ^ data[264] ^ data[600] ^ data[720];
    mix_dup[15] = seed[15] ^ seed[12] ^ data[756] ^ data[838] ^ data[858];
    mix_dup[16] = seed[16] ^ seed[19] ^ data[291] ^ data[321] ^ data[957];
    mix_dup[17] = seed[17] ^ seed[26] ^ data[407] ^ data[783] ^ data[976];
    mix_dup[18] = seed[18] ^ seed[1] ^ data[186] ^ data[272] ^ data[719];
    mix_dup[19] = seed[19] ^ seed[8] ^ data[1] ^ data[221] ^ data[782];
    mix_dup[20] = seed[20] ^ seed[15] ^ data[288] ^ data[666] ^ data[667];
    mix_dup[21] = seed[21] ^ seed[22] ^ data[769] ^ data[879] ^ data[884];
    mix_dup[22] = seed[22] ^ seed[29] ^ data[463] ^ data[596] ^ data[1010];
    mix_dup[23] = seed[23] ^ seed[4] ^ data[777] ^ data[786] ^ data[982];
    mix_dup[24] = seed[24] ^ seed[11] ^ data[325] ^ data[532] ^ data[616];
    mix_dup[25] = seed[25] ^ seed[18] ^ data[514] ^ data[850] ^ data[1016];
    mix_dup[26] = seed[26] ^ seed[25] ^ data[40] ^ data[629] ^ data[653];
    mix_dup[27] = seed[27] ^ seed[0] ^ data[293] ^ data[586] ^ data[1007];
    mix_dup[28] = seed[28] ^ seed[7] ^ data[48] ^ data[249] ^ data[976];
    mix_dup[29] = seed[29] ^ seed[14] ^ data[502] ^ data[600] ^ data[908];
    mix_dup[30] = seed[30] ^ seed[21] ^ data[81] ^ data[279] ^ data[803];
    mix_dup[31] = seed[31] ^ seed[28] ^ data[27] ^ data[560] ^ data[983];
  endfunction
endpackage

module sub_lane (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module ref_lane (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module sub_nl_short (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 3; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module ref_nl_short (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 3; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module sub_nl_after (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
    if (!valid) o = bank[src];
  end
endmodule

module ref_nl_after (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
    if (!valid) o = bank[src];
  end
endmodule

module sub_nl_part (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix_part(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module ref_nl_part (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix_part(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module sub_nl_dup (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix_dup(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule

module ref_nl_dup (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix_dup(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule
`ifdef T_SELF
module sub_nl_cross (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[(i+1)%4];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_nl_prev (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[(i+3)%4];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_nl_before (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      if (valid && int'(src) == i) o = bank[i];
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_nl_alias (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(bank[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_nl_accum (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q)) ^ bank[i];
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule
`endif
`ifdef T_SELF
module sub_nl_cond (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      if (data_q[0]) bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) o = bank[i];
    end
  end
endmodule
`endif

module sub_nl_rewrite (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) begin
        o = bank[i];
        bank[i] = ~bank[i];
      end
    end
  end
endmodule

module ref_nl_rewrite (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) begin
        o = bank[i];
        bank[i] = ~bank[i];
      end
    end
  end
endmodule

module sub_nl_xwrite (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  /*verilator hier_block*/
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) begin
        o = bank[i];
        bank[(i+1)%4] = '0;
      end
    end
  end
endmodule

module ref_nl_xwrite (
    input logic clk,
    input logic [3:0][31:0] seed_in,
    input logic [1023:0] data_in,
    input logic [1:0] src,
    input logic valid,
    output logic [31:0] o,
    output real rout
);
  logic [3:0][31:0] bank;
  logic [3:0][31:0] seed_q;
  logic [1023:0] data_q;
  assign rout = real'(src);
  always_ff @(posedge clk) begin
    seed_q <= seed_in;
    data_q <= {data_in[7:0], data_in[1023:8]};
  end
  always_comb begin
    o = '0;
    for (int i = 0; i < 4; i++) begin
      bank[i] = lane_pkg::mix(.seed(seed_q[i]), .data(data_q));
      if (valid && int'(src) == i) begin
        o = bank[i];
        bank[(i+1)%4] = '0;
      end
    end
  end
endmodule

module t (
    input clk
);
  logic [3:0][31:0] seed_in = '0;
  logic [1023:0] data_in = '0;
  logic [1:0] src;
  logic valid;
  int cyc = 0;
  assign src = cyc[2:1];
  assign valid = cyc[3:0] != 4'hf;
  logic [31:0] o_lane;
  real s_lane;
  sub_lane u_lane (.clk, .seed_in, .data_in, .src, .valid, .o(o_lane), .rout(s_lane));
  logic [31:0] p_lane;
  real q_lane;
  ref_lane f_lane (.clk, .seed_in, .data_in, .src, .valid, .o(p_lane), .rout(q_lane));
  logic [31:0] o_nl_short;
  real s_nl_short;
  sub_nl_short u_nl_short (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_short), .rout(s_nl_short));
  logic [31:0] p_nl_short;
  real q_nl_short;
  ref_nl_short f_nl_short (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_short), .rout(q_nl_short));
  logic [31:0] o_nl_after;
  real s_nl_after;
  sub_nl_after u_nl_after (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_after), .rout(s_nl_after));
  logic [31:0] p_nl_after;
  real q_nl_after;
  ref_nl_after f_nl_after (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_after), .rout(q_nl_after));
  logic [31:0] o_nl_part;
  real s_nl_part;
  sub_nl_part u_nl_part (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_part), .rout(s_nl_part));
  logic [31:0] p_nl_part;
  real q_nl_part;
  ref_nl_part f_nl_part (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_part), .rout(q_nl_part));
  logic [31:0] o_nl_dup;
  real s_nl_dup;
  sub_nl_dup u_nl_dup (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_dup), .rout(s_nl_dup));
  logic [31:0] p_nl_dup;
  real q_nl_dup;
  ref_nl_dup f_nl_dup (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_dup), .rout(q_nl_dup));
`ifdef T_SELF
  logic [31:0] o_nl_cross;
  real s_nl_cross;
  sub_nl_cross u_nl_cross (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_cross), .rout(s_nl_cross));
`endif
`ifdef T_SELF
  logic [31:0] o_nl_prev;
  real s_nl_prev;
  sub_nl_prev u_nl_prev (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_prev), .rout(s_nl_prev));
`endif
`ifdef T_SELF
  logic [31:0] o_nl_before;
  real s_nl_before;
  sub_nl_before u_nl_before (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_before), .rout(s_nl_before));
`endif
`ifdef T_SELF
  logic [31:0] o_nl_alias;
  real s_nl_alias;
  sub_nl_alias u_nl_alias (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_alias), .rout(s_nl_alias));
`endif
`ifdef T_SELF
  logic [31:0] o_nl_accum;
  real s_nl_accum;
  sub_nl_accum u_nl_accum (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_accum), .rout(s_nl_accum));
`endif
`ifdef T_SELF
  logic [31:0] o_nl_cond;
  real s_nl_cond;
  sub_nl_cond u_nl_cond (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_cond), .rout(s_nl_cond));
`endif

  logic [31:0] o_nl_rewrite;
  real s_nl_rewrite;
  sub_nl_rewrite u_nl_rewrite (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_rewrite), .rout(s_nl_rewrite));
  logic [31:0] p_nl_rewrite;
  real q_nl_rewrite;
  ref_nl_rewrite f_nl_rewrite (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_rewrite), .rout(q_nl_rewrite));
  logic [31:0] o_nl_xwrite;
  real s_nl_xwrite;
  sub_nl_xwrite u_nl_xwrite (.clk, .seed_in, .data_in, .src, .valid, .o(o_nl_xwrite), .rout(s_nl_xwrite));
  logic [31:0] p_nl_xwrite;
  real q_nl_xwrite;
  ref_nl_xwrite f_nl_xwrite (.clk, .seed_in, .data_in, .src, .valid, .o(p_nl_xwrite), .rout(q_nl_xwrite));
  always @(posedge clk) begin
    cyc <= cyc + 1;
    seed_in <= {seed_in[2:0], seed_in[3] ^ (cyc * 32'h9e3779b9)};
    data_in <= {data_in[1000:0], data_in[1023:1001]} ^ 1024'(cyc * 32'h85ebca6b);
    if (cyc > 2) begin
      `checkh(o_lane, p_lane);
      `checkh(o_nl_short, p_nl_short);
      `checkh(o_nl_after, p_nl_after);
      `checkh(o_nl_part, p_nl_part);
      `checkh(o_nl_dup, p_nl_dup);
      `checkh(o_nl_rewrite, p_nl_rewrite);
      `checkh(o_nl_xwrite, p_nl_xwrite);
    end
    if (cyc == 90) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
