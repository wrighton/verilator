// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Streams and bit-stream casts of small fixed-size unpacked arrays, moved element by element
// without the run-time bit-stream walker (IEEE 1800-2023 6.24.3, 11.4.14)

module t;
  typedef logic [7:0] asc4_t[4];
  typedef logic [7:0] desc4_t[3:0];
  typedef logic [7:0] asc32_t[32];
  typedef logic [4:0] desc32_t[31:0];
  typedef logic [31:0] v32_t;
  typedef logic [159:0] v160_t;
  typedef logic [255:0] v256_t;
  typedef struct {
    logic [2:0] x;
    asc4_t m;
  } s_t;

  initial begin
    begin
      // 4 elements: stream targets, ascending then descending
      asc4_t a4;
      desc4_t d4;
      logic [31:0] v32;
      logic [39:0] v40;
      v32 = 32'h1122_3344;
      {>>{a4}} = v32;
      `checkh(a4[0], 8'h11);
      `checkh(a4[3], 8'h44);
      {>>{d4}} = v32;
      `checkh(d4[3], 8'h11);
      `checkh(d4[0], 8'h44);
      // Stream sources, the same width and wider, left-justified
      v32 = {>>{d4}};
      `checkh(v32, 32'h1122_3344);
      a4[0] = 8'haa;
      v32 = {>>{a4}};
      `checkh(v32, 32'haa22_3344);
      v40 = {>>{a4}};
      `checkh(v40, 40'haa22_3344_00);
      v32 = {<<8{a4}};
      `checkh(v32, 32'h4433_22aa);
      // Bit-stream casts both ways
      a4 = asc4_t'(32'hdead_beef);
      `checkh(a4[0], 8'hde);
      `checkh(a4[3], 8'hef);
      v32 = v32_t'(a4);
      `checkh(v32, 32'hdead_beef);
      d4 = desc4_t'(32'h0102_0304);
      `checkh(d4[3], 8'h01);
      v32 = v32_t'(d4);
      `checkh(v32, 32'h0102_0304);
    end
    begin
      // A struct member and an array element
      s_t s;
      asc4_t aa[2];
      logic [31:0] v32;
      {>>{s.m}} = 32'h5566_7788;
      `checkh(s.m[1], 8'h66);
      v32 = {>>{s.m}};
      `checkh(v32, 32'h5566_7788);
      aa[1] = asc4_t'(32'h99aa_bbcc);
      `checkh(aa[1][2], 8'hbb);
      v32 = {>>{aa[1]}};
      `checkh(v32, 32'h99aa_bbcc);
    end
    begin
      // 32 elements
      asc32_t a32;
      desc32_t d32;
      logic [159:0] v160;
      logic [255:0] v256;
      logic [255:0] exp256;
      logic [159:0] exp160;
      int k;
      for (int i = 0; i < 256; i += 32) v256[i+:32] = 32'h9e37_79b9 * (i + 1);
      {>>{a32}} = v256;
      k = 0;
      foreach (a32[i]) begin
        `checkh(a32[i], v256[255-k*8-:8]);
        ++k;
      end
      a32[5] = 8'h5a;
      v256 = {>>{a32}};
      k = 0;
      foreach (a32[i]) begin
        exp256[255-k*8-:8] = a32[i];
        ++k;
      end
      `checkh(v256, exp256);
      v256 = {<<8{a32}};
      k = 0;
      foreach (a32[i]) begin
        exp256[k*8+:8] = a32[i];
        ++k;
      end
      `checkh(v256, exp256);
      a32 = asc32_t'(exp256);
      v256 = v256_t'(a32);
      `checkh(v256, exp256);
      // Descending, of 5-bit elements
      v160 = exp256[159:0];
      d32 = desc32_t'(v160);
      k = 0;
      foreach (d32[i]) begin
        `checkh(d32[i], v160[159-k*5-:5]);
        ++k;
      end
      d32[0] = 5'h1f;
      v160 = v160_t'(d32);
      k = 0;
      foreach (d32[i]) begin
        exp160[159-k*5-:5] = d32[i];
        ++k;
      end
      `checkh(v160, exp160);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
