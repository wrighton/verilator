// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Large combinational processes are skipped while what they read is unchanged. Each result is
// compared in each cycle with the same computed in another way.
module t (
    input clk
);
  localparam bit [31:0] POLY = 32'h04c1_1db7;

  int cyc = 0;
  bit [63:0] rnd = 64'h9e37_79b9_7f4a_7c15;
  bit [255:0] data[2] = '{256'h0, {8{32'h0bad_cafe}}};
  bit sel = 1'b0;
  wire [255:0] x = data[sel];
  bit [31:0] arr[8] = '{0: 32'd1, default: 32'd0};
  bit en = 1'b1;

  // CRC, by the bit
  logic [31:0] crc;
  always_comb begin
    crc = '1;
    for (int i = 255; i >= 0; --i) begin
      crc = {crc[30:0], 1'b0} ^ ((crc[31] ^ x[i]) ? POLY : 32'd0);
    end
  end
  // CRC, by the byte
  function automatic bit [31:0] crc_bytes(bit [255:0] from);
    static bit [31:0] tab[256];
    static bit tab_done = 0;
    if (!tab_done) begin
      foreach (tab[b]) begin
        tab[b] = 32'(b) << 24;
        repeat (8) tab[b] = tab[b][31] ? (tab[b] << 1) ^ POLY : tab[b] << 1;
      end
      tab_done = 1;
    end
    crc_bytes = 32'hffff_ffff;
    for (int b = 31; b >= 0; --b) begin
      crc_bytes = (crc_bytes << 8) ^ tab[crc_bytes[31:24]^from[8*b+:8]];
    end
  endfunction

  // CRC in BCD: reads the result of a skipped process
  logic [39:0] bcd;
  always_comb begin
    bcd = '0;
    for (int i = 31; i >= 0; --i) begin
      for (int d = 0; d < 10; ++d) begin
        if (bcd[4*d+:4] > 4'd4) bcd[4*d+:4] = bcd[4*d+:4] + 4'd3;
      end
      bcd = {bcd[38:0], crc[i]};
    end
  end
  function automatic bit [39:0] bcd_div(bit [31:0] value);
    for (int d = 0; d < 10; ++d) begin
      bcd_div[4*d+:4] = 4'(value % 10);
      value /= 10;
    end
  endfunction

  // CRC of an unpacked array
  logic [31:0] arr_crc;
  always_comb begin
    arr_crc = '1;
    for (int i = 255; i >= 0; --i) begin
      arr_crc = {arr_crc[30:0], 1'b0} ^ ((arr_crc[31] ^ arr[i/32][i%32]) ? POLY : 32'd0);
    end
  end

  // Latch
  logic [255:0] lat;
  always_latch begin
    if (en) begin
      lat[255] = x[255];
      for (int i = 254; i >= 0; --i) lat[i] = lat[i+1] ^ x[i];
    end
  end
  function automatic bit [255:0] xor_up(bit [255:0] from);
    for (int by = 1; by < 256; by *= 2) from ^= from >> by;
    return from;
  endfunction
  bit [255:0] lat_q;

  // Results that are public or forced: never skipped
  logic [31:0] pub  /*verilator public_flat_rw*/;
  always_comb begin
    pub = 32'd0;
    for (int i = 0; i < 256; ++i) if (x[i]) pub = pub + 32'(i);
  end
  logic [31:0] forced;
  always_comb begin
    forced = 32'd0;
    for (int i = 255; i >= 0; --i) if (x[i]) forced = forced + 32'(i);
  end
  function automatic bit [31:0] sum_ones(bit [255:0] from);
    bit [255:0] mask;
    sum_ones = 0;
    for (int k = 0; k < 8; ++k) begin
      foreach (mask[i]) mask[i] = 1'(i >> k);
      sum_ones += $countones(from & mask) << k;
    end
  endfunction

  // $display: never skipped
  always_comb begin
    logic [31:0] n;
    n = 32'd0;
    for (int i = 0; i < 256; ++i) if (x[i]) n = n + 32'(i / 256 + 2);
    $display("comb %0d", n);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    rnd <= {rnd[62:0], rnd[63] ^ rnd[62] ^ rnd[60] ^ rnd[59]};
    // The element that is not read changes in each cycle
    data[!sel] <= {data[!sel][191:0], rnd};
    // One bit of the element that is read, and back
    if (cyc % 8 inside {2, 3}) data[sel][8'(cyc/8*37)] <= !x[8'(cyc/8*37)];
    if (cyc % 8 == 6) sel <= rnd[5];
    // At first and later to the value a copy starts with
    if (cyc % 40 == 0) arr <= '{default: 32'd0};
    else if (cyc % 5 == 1) arr[rnd[6:4]][rnd[11:7]] <= rnd[12];
    en <= cyc % 9 < 6;

    `checkh(crc, crc_bytes(x));
    `checkh(bcd, bcd_div(crc_bytes(x)));
    `checkh(arr_crc, crc_bytes({arr[7], arr[6], arr[5], arr[4], arr[3], arr[2], arr[1], arr[0]}));
    if (en) lat_q <= xor_up(x);
    `checkh(lat, en ? xor_up(x) : lat_q);
    $display("seq %0d", 2 * $countones(x));
    `checkh(pub, sum_ones(x));
    if (cyc % 20 inside {[4 : 9]}) begin
      if (cyc % 20 == 4) force forced = 32'h600d_f00d;
      else `checkh(forced, 32'h600d_f00d);
      if (cyc % 20 == 9) release forced;
    end
    else if (cyc % 20 != 10) `checkh(forced, sum_ones(x));
    if (cyc == 104) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
