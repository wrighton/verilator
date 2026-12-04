// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2009 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);

  integer cyc = 0;

  reg [6:0] mem1d;
  reg [6:0] mem2d[5:0];
  reg [6:0] mem3d[4:0][5:0];

  integer i, j, k;

  // Four different test cases for out of bounds
  //   =
  //   <=
  //   Continuous assigns
  //   Output pin interconnect (also covers cont assigns)
  // Each with both bit selects and array selects

  initial begin
    mem1d[0] = 1'b0;
    i = 7;
    mem1d[i] = 1'b1;
    if (mem1d[0] !== 1'b0) $stop;
    //
    for (i = 0; i < 8; i = i + 1) begin
      for (j = 0; j < 8; j = j + 1) begin
        for (k = 0; k < 8; k = k + 1) begin
          mem1d[k] = k[0];
          mem2d[j][k] = j[0] + k[0];
          mem3d[i][j][k] = i[0] + j[0] + k[0];
        end
      end
    end
    for (i = 0; i < 5; i = i + 1) begin
      for (j = 0; j < 6; j = j + 1) begin
        for (k = 0; k < 7; k = k + 1) begin
          if (mem1d[k] !== k[0]) $stop;
          if (mem2d[j][k] !== j[0] + k[0]) $stop;
          if (mem3d[i][j][k] !== i[0] + j[0] + k[0]) $stop;
        end
      end
    end
  end

  integer wi;
  wire [31:0] wd = cyc;
  reg [31:0] reg2d[6:0];
  always @(posedge clk) reg2d[wi[2:0]] <= wd;

  always @(posedge clk) begin
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d reg2d[%0d]=%0x wd=%0x\n", $time, cyc, wi[2:0], reg2d[wi[2:0]], wd);
`endif
    cyc <= cyc + 1;
    if (cyc < 10) begin
      wi <= 0;
    end
    else if (cyc == 10) begin
      wi <= 1;
    end
    else if (cyc == 11) begin
      if (reg2d[0] !== 10) $stop;
      wi <= 6;
    end
    else if (cyc == 12) begin
      if (reg2d[0] !== 10) $stop;
      if (reg2d[1] !== 11) $stop;
      wi <= 7;  // Will be ignored
    end
    else if (cyc == 13) begin
      if (reg2d[0] !== 10) $stop;
      if (reg2d[1] !== 11) $stop;
      if (reg2d[6] !== 12) $stop;
    end
    else if (cyc == 14) begin
      if (reg2d[0] !== 10) $stop;
      if (reg2d[1] !== 11) $stop;
      if (reg2d[6] !== 12) $stop;
    end
    else if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // An element out of range in a concatenation or stream target writes nothing, and the other
  // parts are written (IEEE 1800-2023 11.5.1)
  reg [7:0] ob[4];
  reg [7:0] ox;
  reg [7:0] oy;
  integer oi = 5;
  integer ocalls = 0;
  function automatic integer oidx();
    ocalls = ocalls + 1;
    return 5;
  endfunction
  function automatic void oout(output reg [23:0] v);
    v = 24'h112233;
  endfunction
  initial begin
    for (int n = 0; n < 4; n = n + 1) ob[n] = 8'h00;
    {>>{ox, ob[oi], oy}} = 24'h112233;
    if (ox !== 8'h11 || oy !== 8'h33) $stop;
    {<<8{ox, ob[oi], oy}} = 24'h445566;
    if (ox !== 8'h66 || oy !== 8'h44) $stop;
    {>>{ob[oi], ox, oy}} = 24'h778899;
    if (ox !== 8'h88 || oy !== 8'h99) $stop;
    {>>{ox, oy, ob[oi]}} = 24'haabbcc;
    if (ox !== 8'haa || oy !== 8'hbb) $stop;
    {>>{ox, ob[oidx()], oy}} = 24'h112233;
    if (ox !== 8'h11 || oy !== 8'h33 || ocalls !== 1) $stop;
    oout({>>{ox, ob[oi], oy}});
    if (ox !== 8'h11 || oy !== 8'h33) $stop;
    {ox, ob[oi], oy} = 24'hddeeff;
    if (ox !== 8'hdd || oy !== 8'hff) $stop;
    if (ob[0] !== 8'h00 || ob[1] !== 8'h00 || ob[2] !== 8'h00 || ob[3] !== 8'h00) $stop;
  end
  reg [7:0] nb[4];
  reg [7:0] nx;
  reg [7:0] ny;
  always @(posedge clk) begin
    if (cyc == 20) {>>{nx, nb[oi], ny}} <= 24'h445566;
    if (cyc == 21 && (nx !== 8'h44 || ny !== 8'h66)) $stop;
  end
endmodule
