// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%x exp='b%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Drivers of parts of a wired net, merged with a driver that may drive z, leave the bits none
// of them drives z (IEEE 1800-2023 6.6.3), however many there are and wherever the z driver is
module t (
    input clk
);
  integer cyc = 0;
  logic [3:0] lfsr = 4'b1011;
  wire en = lfsr[0];
  wire [3:0] v = {lfsr[2:0], lfsr[3]};
  wire b = lfsr[1];
  wire c = lfsr[2];
  wire d = lfsr[3];
  // The driver that may drive z first
  wor [3:0] or_first;
  assign or_first = en ? v : 4'bzzzz;
  assign or_first[0] = b;
  assign or_first[1] = c;
  assign or_first[2] = d;
  wand [3:0] and_first;
  assign and_first = en ? v : 4'bzzzz;
  assign and_first[0] = b;
  assign and_first[1] = c;
  assign and_first[2] = d;
  // Last, with more drivers of parts
  wor [5:0] or_last;
  assign or_last[0] = b;
  assign or_last[1] = c;
  assign or_last[2] = d;
  assign or_last[3] = b;
  assign or_last[3] = c;
  assign or_last = en ? {2'b00, v} : 6'bzzzzzz;
  wand [5:0] and_last;
  assign and_last[0] = b;
  assign and_last[1] = c;
  assign and_last[2] = d;
  assign and_last[3] = b;
  assign and_last[3] = c;
  assign and_last = en ? {2'b11, v} : 6'bzzzzzz;

  // Merged with drivers of parts and of the whole net that drive no z, in either order
  wor [3:0] or_part_whole;
  assign or_part_whole[0] = b;
  assign or_part_whole = {c, c, d, d};
  assign or_part_whole = en ? v : 4'bzzzz;
  wor [3:0] or_whole_part;
  assign or_whole_part = {c, c, d, d};
  assign or_whole_part[0] = b;
  assign or_whole_part = en ? v : 4'bzzzz;
  wand [3:0] and_part_whole;
  assign and_part_whole[0] = b;
  assign and_part_whole = {c, c, d, d};
  assign and_part_whole = en ? v : 4'bzzzz;
  wand [3:0] and_whole_part;
  assign and_whole_part = {c, c, d, d};
  assign and_whole_part[0] = b;
  assign and_whole_part = en ? v : 4'bzzzz;

  // Pulled bits that no driver drives, beside a bit of several drivers
  wor [3:0] or_pulled;
  pullup (or_pulled[3]);
  pulldown (or_pulled[2]);
  assign or_pulled[0] = b;
  assign or_pulled[0] = c;
  assign or_pulled[1] = d;
  wand [3:0] and_pulled;
  pullup (and_pulled[3]);
  pulldown (and_pulled[2]);
  assign and_pulled[0] = b;
  assign and_pulled[0] = c;
  assign and_pulled[1] = d;
  wor [3:0] or_pulled_whole;
  pullup (or_pulled_whole);
  assign or_pulled_whole[0] = b;
  assign or_pulled_whole[0] = c;
  wand [3:0] and_pulled_whole;
  pullup (and_pulled_whole);
  assign and_pulled_whole[0] = b;
  assign and_pulled_whole[0] = c;
  // Several runs of driven bits, none at bit 0, with pulled bits between them
  wor [6:0] or_runs;
  pullup (or_runs[0]);
  pulldown (or_runs[3]);
  pullup (or_runs[6]);
  assign or_runs[2:1] = {b, c};
  assign or_runs[1] = d;
  assign or_runs[5:4] = {c, d};
  assign or_runs[4] = b;
  wand [6:0] and_runs;
  pulldown (and_runs[0]);
  pullup (and_runs[3]);
  pulldown (and_runs[6]);
  assign and_runs[2:1] = {b, c};
  assign and_runs[1] = d;
  assign and_runs[5:4] = {c, d};
  assign and_runs[4] = b;

  always @(posedge clk) begin
    `checkb(or_pulled, {2'b10, d, b | c});
    `checkb(and_pulled, {2'b10, d, b & c});
    `checkb(or_pulled_whole, {3'b111, b | c});
    `checkb(and_pulled_whole, {3'b111, b & c});
    `checkb(or_runs, {1'b1, c, d | b, 1'b0, b, c | d, 1'b1});
    `checkb(and_runs, {1'b0, c, d & b, 1'b1, b, c & d, 1'b0});
    // The drivers of the whole net drive every bit
    `checkb(or_part_whole, (en ? v : 4'b0) | {c, c, d, d | b});
    `checkb(or_whole_part, (en ? v : 4'b0) | {c, c, d, d | b});
    `checkb(and_part_whole, (en ? v : 4'b1111) & {c, c, d, d & b});
    `checkb(and_whole_part, (en ? v : 4'b1111) & {c, c, d, d & b});
    if (en) begin
      `checkb(or_first, v | {1'b0, d, c, b});
      `checkb(and_first, v & {1'b1, d, c, b});
      `checkb(or_last, {2'b00, v | {b | c, d, c, b}});
      `checkb(and_last, {2'b11, v & {b & c, d, c, b}});
    end
    else begin
      `checkb(or_first[3] === 1'bz, 1'b1);
      `checkb(or_first[2:0], {d, c, b});
      `checkb(and_first[3] === 1'bz, 1'b1);
      `checkb(and_first[2:0], {d, c, b});
      `checkb(or_last[5:4] === 2'bzz, 1'b1);
      `checkb(or_last[3:0], {b | c, d, c, b});
      `checkb(and_last[5:4] === 2'bzz, 1'b1);
      `checkb(and_last[3:0], {b & c, d, c, b});
    end
    cyc <= cyc + 1;
    lfsr <= {lfsr[2:0], lfsr[3] ^ lfsr[2]};
    if (cyc == 30) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
