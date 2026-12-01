// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  real idx;
  int cnt;
} elem_t;

typedef struct {
  int val;
  int que[$];
} holder_t;

function automatic int len(const ref elem_t q[$]);
  return q.size();
endfunction

function automatic void add_elem(ref elem_t q[$], input int cnt);
  elem_t e;
  e.idx = cnt / 4.0;
  e.cnt = cnt;
  q.push_back(e);
endfunction

// No dimension is a power of two, so an index may be past its end
class Cls;
  elem_t arr1d[5][$];
  elem_t arr2d[3][6][$];
  elem_t arr3d[3][5][7][$];

  // Each queue gets as many elements as the sum of its indexes
  function void fill();
    foreach (arr1d[i]) repeat (i) add_elem(arr1d[i], i);
    foreach (arr2d[i, j]) repeat (i + j) add_elem(arr2d[i][j], 10 * i + j);
    foreach (arr3d[i, j, k]) repeat (i + j + k) add_elem(arr3d[i][j][k], 100 * i + 10 * j + k);
  endfunction

  function int f1(int i);
    return len(arr1d[i]);
  endfunction
  function int f2(int i, int j);
    return len(arr2d[i][j]);
  endfunction
  function int f3(int i, int j, int k);
    return len(arr3d[i][j][k]);
  endfunction

  // Counted with one index for count_all the dimensions
  function int count_all();
    int total = 0;
    for (int n = 3 * 5 * 7; n > 0; --n) begin
      total += arr3d[(n-1)/35][(n-1)/7%5][(n-1)%7].size();
      if (n <= 18) total += arr2d[(n-1)/6][(n-1)%6].size() + (n <= 5 ? arr1d[n-1].size() : 0);
    end
    return total;
  endfunction
endclass

module t;
  int rows[5][3][$];
  int below_queue[3][$];
  int below_dynamic[3][];
  int below_assoc[3][string];

  task automatic add(ref int q[$], input int value);
    q.push_front(value);
  endtask
  task automatic add_called(ref int q[$], input int value);
    // verilator no_inline_task
    q.push_front(value);
  endtask

  function automatic int get(const ref int x);
    return x;
  endfunction
  function automatic void set(ref int x, input int value);
    x = value;
  endfunction

  initial begin
    Cls obj;
    holder_t objs[3];
    int sum;

    obj = new;
    `checkd(obj.f3(2, 4, 6), 0);
    obj.fill();
    foreach (obj.arr1d[i]) begin
      `checkd(obj.f1(i), i);
      `checkd(len(obj.arr1d[i]), i);
    end
    foreach (obj.arr2d[i, j]) begin
      `checkd(obj.f2(i, j), i + j);
      `checkd(len(obj.arr2d[i][j]), i + j);
    end
    foreach (obj.arr3d[i, j, k]) begin
      `checkd(obj.f3(i, j, k), i + j + k);
      `checkd(len(obj.arr3d[i][j][k]), i + j + k);
      if (i + j + k > 0) begin
        `checkd(obj.arr3d[i][j][k][$].cnt, 100 * i + 10 * j + k);
        `checkr(obj.arr3d[i][j][k][0].idx, (100 * i + 10 * j + k) / 4.0);
      end
    end

    // Past the end of a dimension
    sum = obj.count_all();
    `checkd(sum, 10 + 63 + 630);
    for (int i = 0; i < 8; ++i) begin
      `checkd(obj.f1(i), i < 5 ? i : 0);
      `checkd(len(obj.arr2d[1][i]), i < 6 ? 1 + i : 0);
      `checkd(len(obj.arr3d[2][i][3]), i < 5 ? 5 + i : 0);
      `checkd(len(obj.arr3d[i][1][1]), i < 3 ? 2 + i : 0);
      if (i >= 5) add_elem(obj.arr1d[i], 1);
      if (i >= 6) add_elem(obj.arr2d[1][i], 1);
      if (i >= 3) add_elem(obj.arr3d[i][4][6], 1);
      if (i == 7) add_elem(obj.arr3d[0][0][i], 1);
    end
    `checkd(obj.count_all(), sum);
    add_elem(obj.arr3d[0][0][0], 5);
    `checkd(obj.count_all(), sum + 1);

    // A queue that is a member, of an array's element
    foreach (objs[i]) begin
      objs[i].val = -i;
      add(objs[i].que, 70 + i);
      add_called(objs[i].que, 80 + i);
    end
    foreach (objs[i]) begin
      `checkd(objs[i].que.size(), 2);
      `checkd(objs[i].que[0], 80 + i);
      `checkd(objs[i].que[1], 70 + i);
      `checkd(objs[i].val, -i);
    end

    // Tasks of the module
    for (int n = 0; n < 30; ++n) begin
      if (n % 2 == 0) add(rows[n%5][n%3], n);
      else add_called(rows[n%5][n%3], n);
    end
    foreach (rows[i, j]) begin
      `checkd(rows[i][j].size(), 2);
      `checkd(rows[i][j][0] - rows[i][j][1], 15);
      `checkd(rows[i][j][1] % 5, i);
      `checkd(rows[i][j][1] % 3, j);
    end

    // An element below a dimension of variable size
    foreach (below_queue[i]) begin
      below_queue[i] = '{1, 2, 3};
      below_dynamic[i] = new[4];
      set(below_queue[i][i], 20 + i);
      set(below_dynamic[i][3-i], 30 + i);
      below_assoc[i]["old"] = 6;
      set(below_assoc[i]["old"], 40 + i);
    end
    foreach (below_queue[i]) begin
      for (int j = 0; j < 3; ++j) `checkd(get(below_queue[i][j]), i == j ? 20 + i : 1 + j);
      for (int j = 0; j < 4; ++j) `checkd(get(below_dynamic[i][j]), i + j == 3 ? 30 + i : 0);
      `checkd(get(below_assoc[i]["old"]), 40 + i);
      `checkd(below_assoc[i].size(), 1);
      `checkd(get(below_queue[i][3+i]), 0);
      `checkd(below_queue[i].size(), 3);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
