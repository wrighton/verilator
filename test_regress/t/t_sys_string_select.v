// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define STRINGIFY(x) `"x`"
// The target gets the value, and the rest of the variable stays
`define check_all(whole, target, text) \
  whole = '1; $sformat(target, "%s", text); due = '1; got = '1; got[$bits(whole)-1:0] = whole; \
  whole = '1; target = text; due[$bits(whole)-1:0] = whole; `checkh(got, due); \
  whole = '1; $swrite(target, text); got[$bits(whole)-1:0] = whole; `checkh(got, due); \
  whole = '1; fd = $fopen(filename, "rb"); `checkh($fgets(target, fd), ($bits(target) + 7) / 8); $fclose(fd); \
  got[$bits(whole)-1:0] = whole; \
  whole = '1; fd = $fopen(filename, "rb"); `checkh($fread(target, fd), ($bits(target) + 7) / 8); $fclose(fd); \
  `checkh(whole, got[$bits(whole)-1:0]); \
  target = text; due[$bits(whole)-1:0] = whole; `checkh(got, due); \
  whole = '1; fd = $fopen(empty, "rb"); `checkh($fgets(target, fd), 0); `checkh($fread(target, fd), 0); $fclose(fd); \
  due = '1; got[$bits(whole)-1:0] = whole; `checkh(got, due)
// verilog_format: on

// $sformat, $swrite, $fgets and $fread into a part of a packed variable, or an element
module t;
  typedef struct packed {
    logic [7:0] high;
    logic [23:0] low;
  } pair_t;
  typedef struct packed {
    logic [3:0] a;
    logic [71:0] b;
    logic [19:0] c;
  } wide_t;
  class Cls;
    pair_t pair;
  endclass

  logic [255:0] got;
  logic [255:0] due;
  string filename;
  string empty;
  int fd;
  int one = 1;
  pair_t pair;
  wide_t wide;
  logic [31:0] w32;
  logic [63:0] w64;
  logic [95:0] w96;
  logic [3:0][7:0] elements;
  logic [31:0] arr[2];
  Cls c = new;
  logic [71:0] queue[$];
  logic [71:0] dyn[];
  logic [71:0] assoc[int];
  wide_t members[$] = '{'1};
  logic [31:0] small_queue[$] = '{'1};

  logic [7:0] nested[int][int];
  logic [71:0] wide_nested[int][int];
  int indexes[$];
  string text;

  // No latch, though the parts are only written if a character is read
  int no_fd = 0;
  logic [15:0] comb_out;
  always_comb void'($fgets(comb_out[7:0], no_fd));
  always_comb void'($fread(comb_out[15:8], no_fd));

  initial begin
    filename = {`STRINGIFY(`TEST_OBJ_DIR), "/chars.dat"};
    fd = $fopen(filename, "wb");
    $fwrite(fd, "ABCDEFGHI");
    $fclose(fd);
    empty = {`STRINGIFY(`TEST_OBJ_DIR), "/empty.dat"};
    fd = $fopen(empty, "wb");
    $fclose(fd);

    // At bit 0
    `check_all(pair, pair.low, "ABC");
    `check_all(w32, w32[7:0], "A");
    `check_all(w64, w64[39:0], "ABCDE");
    `check_all(w96, w96[71:0], "ABCDEFGHI");
    // Elsewhere
    `check_all(pair, pair.high, "A");
    `check_all(w32, w32[19:4], "AB");
    `check_all(w64, w64[one*3+:40], "ABCDE");
    `check_all(w96, w96[80:9], "ABCDEFGHI");
    `check_all(wide, wide.b, "ABCDEFGHI");
    `check_all(elements, elements[2], "A");
    `check_all(elements, elements[one], "A");
    // In an element or an object
    `check_all(arr[1], arr[one][15:0], "AB");
    `check_all(c.pair, c.pair.low, "ABC");

    // Elements that are not of a fixed-size array
    queue = '{'1, '1};
    `check_all(queue[1], queue[1], "ABCDEFGHI");
    `check_all(queue[1], queue[one][31:16], "AB");
    dyn = new[2];
    `check_all(dyn[1], dyn[1], "ABCDEFGHI");
    `check_all(assoc[7], assoc[7], "ABCDEFGHI");
    `check_all(members[0], members[0].b, "ABCDEFGHI");
    `check_all(small_queue[0], small_queue[0], "ABCD");

    // Several parts
    w32 = '1;
    pair = '1;
    $sformat({w32[7:0], pair.high}, "%s", "AB");
    `checkh(w32, 32'hffffff41);
    `checkh(pair, 32'h42ffffff);

    // In conditions
    w32 = '1;
    fd = $fopen(filename, "rb");
    if ($fgets(w32[23:8], fd) != 2 || $fread(w32[7:0], fd) != 1) $stop;
    `checkh(w32, 32'hff414243);
    one = 0;
    while ($fgets(w32[23:8], fd) != 0) ++one;
    `checkh(one, 3);
    `checkh(w32, 32'hff484943);
    $fclose(fd);

    // The indexes of a whole element are evaluated from left to right
    indexes = '{1, 2};
    $sformat(nested[indexes.pop_front()][indexes.pop_front()], "%s", "A");
    `checkh(nested[1][2], 8'h41);
    indexes = '{3, 4};
    $sformat(nested[indexes.pop_front()][int'(indexes.pop_front())], "%s", "B");
    `checkh(nested[3][4], 8'h42);
    indexes = '{5, 6, 7};
    $swrite(nested[indexes.pop_front()][indexes.size()], "C");
    `checkh(nested[5][2], 8'h43);
    indexes = '{6, 7};
    fd = $fopen(filename, "rb");
    `checkh($fgets(nested[indexes.pop_front()][indexes.pop_front()], fd), 1);
    `checkh(nested[6][7], 8'h41);
    $fclose(fd);

    // Also of a wide one
    indexes = '{1, 2};
    $sformat(wide_nested[indexes.pop_front()][indexes.pop_front()], "%s", "ABCDEFGHI");
    `checkh(wide_nested[1][2], 72'h414243444546474849);
    indexes = '{3, 4};
    fd = $fopen(filename, "rb");
    `checkh($fgets(wide_nested[indexes.pop_front()][indexes.pop_front()], fd), 9);
    `checkh(wide_nested[3][4], 72'h414243444546474849);
    $fclose(fd);

    // Those of a part or a wide element are evaluated once, also if nothing is written
    indexes = '{0, 1, 2, 3, 4};
    fd = $fopen(filename, "rb");
    w32 = '1;
    `checkh($fgets(w32[8*indexes.pop_front()+:8], fd), 1);
    `checkh(indexes.size(), 4);
    `checkh(w32, 32'hffffff41);
    $fclose(fd);
    fd = $fopen(empty, "rb");
    `checkh($fgets(w32[8*indexes.pop_front()+:8], fd), 0);
    `checkh(indexes.size(), 3);
    `checkh($fgets(assoc[indexes.pop_front()], fd), 0);
    `checkh(indexes.size(), 2);
    `checkh($fread(queue[indexes.pop_front()], fd), 0);
    `checkh(indexes.size(), 1);
    `checkh($fread(w32[8*indexes.pop_front()+:8], fd), 0);
    `checkh(indexes.size(), 0);
    indexes = '{1};
    text = "abc";
    `checkh($fgets(text[indexes.pop_front()], fd), 0);
    `checkh(indexes.size(), 0);
    if (text != "abc") $stop;
    `checkh(w32, 32'hffffff41);
    $fclose(fd);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
