// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Assignments of a stream of a fixed-size unpacked value to a stream. The bits of the source go to
// the target from the left (IEEE 1800-2023 11.4.14.3).

module t (
    input clk
);

  int cyc = 0;

  // Kinds of sources
  always @(posedge clk) begin
    int ints[2];
    int descending[1:0];
    int more_ints[4];
    int nested[1][2];
    shortint shorts[4];
    struct {
      int upper;
      int lower;
    } members;
    int first;
    int second;
    ints = '{cyc, ~cyc};
    {>>{first, second}} = {>>{ints}};
    `checkh(first, cyc);
    `checkh(second, ~cyc);
    descending = '{cyc + 1, ~cyc};
    {>>{first, second}} = {>>{descending}};
    `checkh(first, cyc + 1);
    `checkh(second, ~cyc);
    more_ints = '{10, 20, 30, 40};
    {>>{first, second}} = {>>{more_ints[1:2]}};
    `checkh(first, 20);
    `checkh(second, 30);
    {>>{first, second}} = {>>{more_ints[cyc%3+:2]}};
    `checkh(first, 10 * (cyc % 3) + 10);
    `checkh(second, 10 * (cyc % 3) + 20);
    nested = '{'{cyc + 2, ~cyc}};
    {>>{first, second}} = {>>{nested}};
    `checkh(first, cyc + 2);
    `checkh(second, ~cyc);
    shorts = '{16'h1234, 16'(cyc), 16'habcd, 16'(~cyc)};
    {>>{first, second}} = {>>{shorts}};
    `checkh(first, {16'h1234, 16'(cyc)});
    `checkh(second, {16'habcd, 16'(~cyc)});
    members.upper = cyc + 3;
    members.lower = ~cyc;
    {>>{first, second}} = {>>{members}};
    `checkh(first, cyc + 3);
    `checkh(second, ~cyc);
  end

  // Kinds of targets
  always @(posedge clk) begin
    int ints[2];
    bit [63:0] packed_value;
    int others[2];
    int more_ints[4];
    shortint shorts[4];
    int queue[$];
    ints = '{cyc, ~cyc};
    {>>{packed_value}} = {>>{ints}};
    `checkh(packed_value, {cyc, ~cyc});
    {>>{others}} = {>>{ints}};
    `checkh(others[0], cyc);
    `checkh(others[1], ~cyc);
    more_ints = '{10, 20, 30, 40};
    {>>{more_ints[1:2]}} = {>>{ints}};
    `checkh(more_ints[0], 10);
    `checkh(more_ints[1], cyc);
    `checkh(more_ints[2], ~cyc);
    `checkh(more_ints[3], 40);
    more_ints = '{10, 20, 30, 40};
    {>>{more_ints[cyc%3+:2]}} = {>>{ints}};
    for (int i = 0; i < 4; ++i) begin
      `checkh(more_ints[i], i == cyc % 3 ? cyc : i == cyc % 3 + 1 ? ~cyc : 10 * i + 10);
    end
    {>>{shorts}} = {>>{ints}};
    `checkh({shorts[0], shorts[1]}, cyc);
    `checkh({shorts[2], shorts[3]}, ~cyc);
    {>>{queue}} = {>>{ints}};
    `checkh(queue.size(), 2);
    `checkh(queue[0], cyc);
    `checkh(queue[1], ~cyc);
  end

  // A target narrower than the source takes the bits it needs from the left
  always @(posedge clk) begin
    int ints[2];
    bit [63:0] packed_value;
    shortint shorts[3];
    struct {
      shortint upper;
      int lower;
    } members;
    ints = '{32'h11223300 + cyc, 32'h55667788};
    {>>{shorts}} = {>>{ints}};
    `checkh(shorts[0], 16'h1122);
    `checkh(shorts[1], 16'h3300 + 16'(cyc));
    `checkh(shorts[2], 16'h5566);
    {>>{members}} = {>>{ints}};
    `checkh(members.upper, 16'h1122);
    `checkh(members.lower, 32'h33005566 + {16'(cyc), 16'h0});
    packed_value = 64'haabbccdd55667700 + 64'(cyc);
    {>>{members}} = {>>{packed_value}};
    `checkh(members.upper, 16'haabb);
    `checkh(members.lower, 32'hccdd5566);
    {<<16{members}} = {>>{packed_value}};
    `checkh(members.upper, 16'h5566);
    `checkh(members.lower, 32'hccddaabb);
  end

  // Reordering streams
  always @(posedge clk) begin
    int ints[2];
    int first;
    int second;
    ints = '{cyc, ~cyc};
    {<<32{first, second}} = {<<32{ints}};
    `checkh(first, cyc);
    `checkh(second, ~cyc);
    {>>{first, second}} = {<<32{ints}};
    `checkh(first, ~cyc);
    `checkh(second, cyc);
    {<<32{first, second}} = {>>{ints}};
    `checkh(first, ~cyc);
    `checkh(second, cyc);
  end

  // The position of the target is evaluated once, before writing it (IEEE 1800-2023 10.4.1)
  always @(posedge clk) begin
    int ints[2];
    int self_indexed[8];
    ints = '{cyc + 5, 6};
    self_indexed = '{default: 0};
    self_indexed[1] = 1;
    {>>{self_indexed[self_indexed[1]+:2]}} = {>>{ints}};
    `checkh(self_indexed[1], cyc + 5);
    `checkh(self_indexed[2], 6);
    for (int i = 3; i < 8; ++i) `checkh(self_indexed[i], 0);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
