// DESCRIPTION: Verilator: Verilog Test module
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int arr[5];
  int x = 0;
  int y = 0;
  int z = 0;
  int w = 0;
  int q[$];

  task automatic incr(input int i, input int expected);
    arr[i] = x++;
    if (i < 5) `checkh(arr[i], expected);
  endtask

  function int get_y;
    y++;
    return y;
  endfunction

  function int get_w(int i);
    w++;
    return i;
  endfunction

  task automatic assign_side_effect(input int i, input int expected);
    arr[i] = get_y();
    if (i < 5) `checkh(arr[i], expected);
  endtask

  task automatic add_z(inout int a);
    a += z;
    z++;
  endtask

  task automatic assign_side_effect_inout(input int i, input int expected);
    if (i < 5) arr[i] = 1;
    add_z(arr[i]);
    if (i < 5) `checkh(arr[i], expected);
  endtask

  task automatic assign_side_effect_method(input int i);
    int aa[int];
    aa[5] = 1;
    aa[9] = 2;
    `checkh(aa.last(arr[i]), 1);
    if (i < 5) `checkh(arr[i], 9);
  endtask

  // Indices with side effects are evaluated once, from left to right, also if one of them is out
  // of range
  int rows[3][4];
  int arr2[2][3][4];
  bit [7:0] words[3];
  task automatic set(output int value);
    value = 9;
  endtask
  task automatic set_two(output bit [1:0] value);
    value = 3;
  endtask
  task automatic index_order(input int i, input int j, input int k);
    foreach (rows[a, b]) rows[a][b] = 1;
    q = '{i, j, k};
    rows[q.pop_front()][q.pop_front()] = 9;
    foreach (rows[a, b]) `checkh(rows[a][b], a == i && b == j ? 9 : 1);
    `checkh(q.size(), 1);
    `checkh(q[0], k);
    q = '{i, j, k};
    rows[q.pop_front()][q.pop_front()] = q.pop_front();
    `checkh(q.size(), 0);
    foreach (rows[a, b]) rows[a][b] = 1;
    q = '{i, j, k};
    set(rows[q.pop_front()][q.pop_front()]);
    foreach (rows[a, b]) `checkh(rows[a][b], a == i && b == j ? 9 : 1);
    `checkh(q.size(), 1);
    foreach (arr2[a, b, c]) arr2[a][b][c] = 1;
    q = '{i, j, k};
    arr2[q.pop_front()][q.pop_front()][q.pop_front()] = 9;
    foreach (arr2[a, b, c]) `checkh(arr2[a][b][c], a == i && b == j && c == k ? 9 : 1);
    `checkh(q.size(), 0);
    foreach (words[a]) words[a] = 0;
    q = '{i, j, k};
    words[q.pop_front()][q.pop_front()+:2] = 3;
    foreach (words[a]) `checkh(words[a], a == i && j < 7 ? 8'h3 << j : 8'h0);
    foreach (words[a]) words[a] = 0;
    q = '{i, j, k};
    set_two(words[q.pop_front()][q.pop_front()+:2]);
    foreach (words[a]) `checkh(words[a], a == i && j < 7 ? 8'h3 << j : 8'h0);
    `checkh(q.size(), 1);
  endtask

  initial begin
    index_order(1, 2, 3);
    index_order(0, 1, 2);
    index_order(1, 2, 5);
    index_order(2, 5, 1);
    index_order(4, 2, 1);

    assign_side_effect_method(2);
    assign_side_effect_method(6);

    incr(0, 0);
    incr(7, 0);
    incr(4, 2);

    assign_side_effect(3, 1);
    assign_side_effect(8, 0);
    assign_side_effect(9, 0);
    assign_side_effect(3, 4);

    assign_side_effect_inout(3, 1);
    assign_side_effect_inout(4, 2);
    assign_side_effect_inout(5, 0);
    assign_side_effect_inout(1, 4);

    y = 0;
    for (int i = 0; i < 10; i++) begin
      arr[get_y()] = i;
      if (y < 5) `checkh(arr[y], i);
      `checkh(y, 2 * i + 1);
      arr[get_y()%(i+1)] = i;
      if (y % (i + 1) < 5) `checkh(arr[y%(i+1)], i);
      `checkh(y, 2 * (i + 1));
    end

    // Side effects in a 'with' clause of an index
    q = '{1, 2};
    arr[q.sum() with (get_w(item))] = 6;
    `checkh(arr[3], 6);
    `checkh(w, 2);
    // Index 7 is out of bounds of arr[5]: the write is dropped, but the index is evaluated once
    arr[q.sum() with (get_w(item))+4] = 7;
    `checkh(w, 4);
    `checkh(arr[3], 6);
    // Side effects in a 'with' clause are kept when its result is folded or unused
    begin
      int zero;
      zero = 0;
      y = (q.sum() with (get_w(item))) * zero;
      `checkh(w, 6);
      y = q.sum() with (get_w(item));
      y = 5;
      `checkh(w, 8);
    end
    // An index is evaluated once, also a pure one with a new value each evaluation
    for (int i = 0; i < 5; i++) arr[i] = 10 * i + 1;
    for (int seed = 1; seed <= 20; seed++) begin
      automatic logic [4:0] bits = 5'b10110;
      int got;
      int after;
      int pos;
      logic bit_got;
      void'($urandom(seed));
      got = arr[$urandom() % 8];
      bit_got = bits[$urandom() % 8];
      after = $urandom();
      void'($urandom(seed));
      pos = $urandom() % 8;
      `checkh(got, pos < 5 ? arr[pos] : 0);
      pos = $urandom() % 8;
      if (pos < 5) `checkh(bit_got, bits[pos]);
      `checkh(after, $urandom());
    end
    // Likewise the index of an increment, and a value split into parts or tested against a set
    for (int seed = 1; seed <= 20; seed++) begin
      int after;
      int pos;
      logic [7:0] a8;
      logic [7:0] b8;
      bit in_set;
      for (int i = 0; i < 5; i++) arr[i] = 10 * i;
      void'($urandom(seed));
      arr[$urandom() % 5] += 1;
      {a8, b8} = 16'($urandom());
      in_set = ($urandom() % 8) inside {1, 3, 5};
      after = $urandom();
      void'($urandom(seed));
      pos = $urandom() % 5;
      `checkh(arr[pos], 10 * pos + 1);
      `checkh(arr.sum(), 101);
      pos = $urandom();
      `checkh({a8, b8}, 16'(pos));
      pos = $urandom() % 8;
      `checkh(in_set, pos == 1 || pos == 3 || pos == 5);
      pos = $urandom();
      `checkh(after, pos);
    end
    // An overwritten value is evaluated
    for (int seed = 1; seed <= 20; seed++) begin
      int unsigned r1;
      int unsigned r2;
      int unsigned r3;
      int unsigned x;
      int unsigned got;
      void'($urandom(seed));
      r1 = $urandom();
      r2 = $urandom();
      r3 = $urandom();
      void'($urandom(seed));
      x = $urandom();
      x = $urandom();
      got = $urandom();
      `checkh(x, r2);
      `checkh(got, r3);
    end
    // A replicated value is evaluated once (IEEE 1800-2023 11.4.12.1)
    for (int seed = 1; seed <= 20; seed++) begin
      logic [63:0] r64;
      logic [95:0] r96;
      int after;
      int pos;
      void'($urandom(seed));
      r64 = {2{$urandom()}};
      r96 = {3{$urandom()}};
      after = $urandom();
      void'($urandom(seed));
      pos = $urandom();
      `checkh(r64, {2{pos}});
      pos = $urandom();
      `checkh(r96, {3{pos}});
      pos = $urandom();
      `checkh(after, pos);
    end
    begin
      logic [63:0] r64;
      y = 0;
      r64 = {2{get_y()}};
      `checkh(y, 1);
      `checkh(r64, {2{32'd1}});
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
