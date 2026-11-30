// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dynamically sized stream target given a source that is not whole elements of it, which IEEE
// 1800-2023 11.4.14.4 and 6.24.3 make an error, with the STREAMWHOLE error disabled: the source
// is zero-filled on the right to the fewest whole elements, then unpacked
module t;
  initial begin
    logic [11:0] s12;
    s12 = 12'habc;
    begin
      byte q8[$];
      // 16'habc0 unpacks as the inverse of packing in bytes: q8[1] is its left byte
      // verilator lint_off STREAMWHOLE
      {<<8{q8}} = s12;
      // verilator lint_on STREAMWHOLE
      `checkh(q8.size(), 2);
      `checkh(q8[0], 8'hc0);
      `checkh(q8[1], 8'hab);
      // verilator lint_off STREAMWHOLE
      {>>{q8}} = s12;
      // verilator lint_on STREAMWHOLE
      `checkh(q8.size(), 2);
      `checkh(q8[0], 8'hab);
      `checkh(q8[1], 8'hc0);
    end
    begin
      bit [2:0] d3[];
      logic [7:0] s8;
      s8 = 8'b1011_0011;
      // 9'b1_0110_0110 sliced from the left in 2 bits, 10 11 00 11 0, the blocks reversed give
      // 9'b0_11_00_11_10, so d3 is 011, 001, 110
      // verilator lint_off STREAMWHOLE
      {<<2{d3}} = s8;
      // verilator lint_on STREAMWHOLE
      `checkh(d3.size(), 3);
      `checkh(d3[0], 3'b011);
      `checkh(d3[1], 3'b001);
      `checkh(d3[2], 3'b110);
      // verilator lint_off STREAMWHOLE
      {<<2{d3}} = 8'b1011_0011;
      // verilator lint_on STREAMWHOLE
      `checkh(d3[0], 3'b011);
      `checkh(d3[1], 3'b001);
      `checkh(d3[2], 3'b110);
    end
    begin
      // The elements of a queue of queues are those of the inner queue
      byte qq[$][$];
      // verilator lint_off STREAMWHOLE
      {>>{qq}} = s12;
      // verilator lint_on STREAMWHOLE
      `checkh(qq.size(), 1);
      `checkh(qq[0].size(), 2);
      `checkh(qq[0][0], 8'hab);
      `checkh(qq[0][1], 8'hc0);
    end
    begin
      // A dynamically sized source is zero-filled the same way at run time, with a warning given
      // once for each source location
      byte q8[$];
      byte qq[$][$];
      bit sb[$];
      sb = {>>{s12}};
      `checkh(sb.size(), 12);
      for (int i = 0; i < 3; ++i) begin
        {<<8{q8}} = sb;
        `checkh(q8.size(), 2);
        `checkh(q8[0], 8'hc0);
        `checkh(q8[1], 8'hab);
        {>>{qq}} = {>>{sb}};
        `checkh(qq.size(), 1);
        `checkh(qq[0].size(), 2);
        `checkh(qq[0][0], 8'hab);
        `checkh(qq[0][1], 8'hc0);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
