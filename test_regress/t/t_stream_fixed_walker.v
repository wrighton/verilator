// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Streams of fixed-size unpacked arrays moved by the run-time bit-stream walker: large arrays,
// computed references, re-ordered sources, and queues and dynamic arrays of them
// (IEEE 1800-2023 11.4.14)

module t;
  typedef logic [7:0] b80_t[80];
  typedef logic [47:0] q3_t[3];
  typedef logic [15:0] h3_t[3];
  typedef logic [5:0] desc4_t[3:0];
  typedef logic [7:0] b2_t[2];
  typedef logic [99:0] w3_t[3];
  typedef logic [3:0] m23_t[2][3];

  // Shared by the cases: a source, and an index not known to Verilator
  logic [639:0] v640;
  int one;

  initial begin
    one = $c32(1);
    for (int i = 0; i < 640; i += 32) v640[i+:32] = 32'h9e37_79b9 * (i + 7);
    begin
      // 80 elements, more than are moved inline
      b80_t b80;
      b80_t bb[2];
      logic [647:0] v648;
      logic [639:0] exp640;
      int k;
      {>>{b80}} = v640;
      k = 0;
      foreach (b80[i]) begin
        `checkh(b80[i], v640[639-k*8-:8]);
        ++k;
      end
      b80[3] = 8'h3c;
      v648 = {>>{b80}};
      k = 0;
      foreach (b80[i]) begin
        exp640[639-k*8-:8] = b80[i];
        ++k;
      end
      `checkh(v648, {exp640, 8'h0});
      // A narrower stream, left-justified and zero-filled on the right
      b80 = {>>{v648[647:648-32]}};
      `checkh(b80[0], exp640[639:632]);
      `checkh(b80[3], 8'h3c);
      `checkh(b80[4], 8'h0);
      `checkh(b80[79], 8'h0);
      bb[one] = {>>{v640[639:640-600]}};
      `checkh(bb[1][74], v640[639-74*8-:8]);
      `checkh(bb[1][75], 8'h0);
    end
    begin
      // Elements of more than 32 bits, at a computed index
      q3_t q3[2];
      logic [143:0] v144;
      v144 = v640[143:0];
      {>>{q3[one]}} = v144;
      `checkh(q3[1][0], v144[143:96]);
      `checkh(q3[1][2], v144[47:0]);
      q3[1][1] = 48'h1234_5678_9abc;
      v144 = {>>{q3[one]}};
      `checkh(v144[95:48], 48'h1234_5678_9abc);
      `checkh(v144[143:96], q3[1][0]);
    end
    begin
      // Results of up to 64 bits, at a computed index
      h3_t h3[2];
      desc4_t d4[2];
      logic [47:0] v48;
      logic [23:0] v24;
      {>>{h3[one]}} = 48'h1111_2222_3333;
      `checkh(h3[1][0], 16'h1111);
      `checkh(h3[1][2], 16'h3333);
      v48 = {>>{h3[one]}};
      `checkh(v48, 48'h1111_2222_3333);
      {>>{d4[one]}} = 24'habcdef;
      `checkh(d4[1][3], 6'h2a);
      `checkh(d4[1][0], 6'h2f);
      v24 = {>>{d4[one]}};
      `checkh(v24, 24'habcdef);
      h3[one] = {>>{32'hffff_eeee}};
      `checkh(h3[1][1], 16'heeee);
      `checkh(h3[1][2], 16'h0);
    end
    begin
      // Re-ordered by a '<<' stream on the left
      logic [7:0] a4[4];
      logic [7:0] a32[32];
      logic [255:0] v256;
      {<<8{a4}} = 32'h1122_3344;
      `checkh(a4[0], 8'h44);
      `checkh(a4[3], 8'h11);
      v256 = v640[255:0];
      {<<8{a32}} = v256;
      `checkh(a32[0], v256[7:0]);
      `checkh(a32[31], v256[255:248]);
    end
    begin
      // Elements of more than 64 bits, and of two dimensions, at a computed index
      w3_t w3[2];
      m23_t m23[2];
      logic [299:0] v300;
      logic [23:0] v24;
      v300 = v640[299:0];
      {>>{w3[one]}} = v300;
      `checkh(w3[1][1], v300[199:100]);
      w3[1][2] = ~w3[1][2];
      v300 = {>>{w3[one]}};
      `checkh(v300[99:0], ~v640[99:0]);
      `checkh(v300[299:100], v640[299:100]);
      {>>{m23[one]}} = 24'h123456;
      `checkh(m23[1][0][0], 4'h1);
      `checkh(m23[1][1][2], 4'h6);
      m23[1][1][0] = 4'hf;
      v24 = {>>{m23[one]}};
      `checkh(v24, 24'h123f56);
    end
    begin
      // Packed values into queues and dynamic arrays of arrays
      b2_t qb2[$];
      b2_t db2[];
      logic [31:0] v32;
      v32 = 32'h1122_3344;
      qb2 = {>>{v32}};
      `checkh(qb2.size(), 2);
      `checkh(qb2[0][1], 8'h22);
      `checkh(qb2[1][0], 8'h33);
      db2 = {<<8{v32}};
      `checkh(db2.size(), 2);
      `checkh(db2[0][0], 8'h44);
      `checkh(db2[1][1], 8'h11);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
