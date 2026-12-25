// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each index with a side effect is evaluated once, those of an element from left to right, also
// where a method call by itself is beside an expression with one. The standard has no order for
// them, but these are the orders of reads.

class Item;
  int data[4];
  Item next[3];
endclass

module t;
  int q[$];
  int calls;

  int rows[4][4];
  int offset_rows[4][2:6];
  int arr[3][4][5];
  bit [7:0] bytes[3];
  bit [3:0][7:0] arr2[3];
  struct {int e[4];} structs[3];
  int queue_rows[$][4];
  int assoc_rows[int][4];
  int queue_elems[$];
  Item items[3];
  int result;

  function automatic int same(input int value);
    ++calls;
    return value;
  endfunction
  function automatic int clear(input int value);
    foreach (rows[a, b]) rows[a][b] = 0;
    foreach (queue_rows[a, b]) queue_rows[a][b] = 0;
    return value;
  endfunction
  function automatic int join_values(input int left, input int right);
    return 100 * left + right;
  endfunction
  task automatic put(output int value);
    value = 9;
  endtask

  // Only element [i][j] was written, and 'left' values are left in the queue
  task automatic check_rows(input int i, input int j, input int left);
    foreach (rows[a, b]) `checkh(rows[a][b], a == i && b == j ? 9 : 0);
    `checkh(q.size(), left);
  endtask
  task automatic start;
    foreach (rows[a, b]) rows[a][b] = 0;
    foreach (arr[a, b, c]) arr[a][b][c] = 0;
    foreach (bytes[a]) bytes[a] = 0;
    foreach (arr2[a]) arr2[a] = 0;
    foreach (queue_elems[a]) queue_elems[a] = 0;
    q = '{1, 2, 3, 4};
    calls = 0;
  endtask

  initial begin
    queue_elems = '{0, 0, 0, 0};
    // Arrays of fixed size
    start();
    rows[q.pop_front()][q.pop_front()] = 9;
    check_rows(1, 2, 2);
    start();
    rows[q.pop_front()][q.pop_front()+1] = 9;
    check_rows(1, 3, 2);
    start();
    rows[q.pop_front()+1][q.pop_front()] = 9;
    check_rows(2, 2, 2);
    start();
    rows[q.pop_front()][same(q.pop_front())] = 9;
    check_rows(1, 2, 2);
    `checkh(calls, 1);
    start();
    rows[q.pop_front()][int'(q.pop_front())] = 9;
    check_rows(1, 2, 2);
    start();
    put(rows[q.pop_front()][q.pop_front()+1]);
    check_rows(1, 3, 2);
    start();
    rows[q.pop_front()][q.pop_front()+1] <= 9;
    #1;
    check_rows(1, 3, 2);
    start();
    rows[q.pop_front()][q.pop_front()] = #1 9;
    check_rows(1, 2, 2);
    start();
    rows[q.pop_front()][q.pop_front()+1] += 9;
    check_rows(1, 3, 2);
    // An index out of range writes nothing, and the others are still evaluated
    start();
    rows[q.pop_front()+7][q.pop_front()] = 9;
    check_rows(-1, -1, 2);
    start();
    rows[q.pop_front()][q.pop_front()+7] = 9;
    check_rows(-1, -1, 2);
    start();
    foreach (offset_rows[a, b]) offset_rows[a][b] = 0;
    q = '{2, 3};
    offset_rows[q.pop_front()][q.pop_front()] = 9;
    foreach (offset_rows[a, b]) `checkh(offset_rows[a][b], a == 2 && b == 3 ? 9 : 0);
    start();
    arr[q.pop_front()][q.pop_front()][q.pop_front()] = 9;
    foreach (arr[a, b, c]) `checkh(arr[a][b][c], a == 1 && b == 2 && c == 3 ? 9 : 0);
    start();
    put(arr[q.pop_front()][q.pop_front()+1][q.pop_front()]);
    foreach (arr[a, b, c]) `checkh(arr[a][b][c], a == 1 && b == 3 && c == 3 ? 9 : 0);
    start();
    arr[q.pop_front()][q.pop_front()][same(q.pop_front())] = 9;
    foreach (arr[a, b, c]) `checkh(arr[a][b][c], a == 1 && b == 2 && c == 3 ? 9 : 0);

    // Several destinations
    start();
    assoc_rows.delete();
    void'($sscanf("7 9", "%d %d", queue_elems[q.pop_front()], rows[q.pop_front()][q.pop_front()]));
    check_rows(2, 3, 1);
    `checkh(queue_elems[1], 7);
    start();
    void'($sscanf($sformatf("%0d 9", q.pop_front()), "%d %d", queue_elems[q.pop_front()],
                  rows[q.pop_front()][q.pop_front()-2]));
    check_rows(3, 2, 0);
    `checkh(queue_elems[2], 1);
    queue_elems[2] = 0;

    // Bits and packed elements in arrays
    start();
    bytes[q.pop_front()][q.pop_front()+1] = 1;
    foreach (bytes[a]) `checkh(bytes[a], a == 1 ? 8'h08 : 8'h0);
    start();
    bytes[q.pop_front()][q.pop_front()+1+:2] = 3;
    foreach (bytes[a]) `checkh(bytes[a], a == 1 ? 8'h18 : 8'h0);
    start();
    arr2[q.pop_front()][q.pop_front()] = 8'h77;
    foreach (arr2[a]) `checkh(arr2[a], a == 1 ? 32'h770000 : 32'h0);
    start();
    arr2[q.pop_front()][q.pop_front()][q.pop_front()] = 1;
    foreach (arr2[a]) `checkh(arr2[a], a == 1 ? 32'h080000 : 32'h0);

    // Below members, and elements of queues and associative arrays
    start();
    foreach (structs[a]) structs[a].e = '{4{0}};
    structs[q.pop_front()].e[q.pop_front()+1] = 9;
    foreach (structs[a])
    foreach (structs[a].e[b]) `checkh(structs[a].e[b], a == 1 && b == 3 ? 9 : 0);
    start();
    foreach (items[a]) items[a] = new;
    foreach (items[a]) foreach (items[a].next[b]) items[a].next[b] = items[b];
    items[q.pop_front()].next[q.pop_front()].data[q.pop_front()] = 9;
    foreach (items[a])
    foreach (items[a].data[b]) `checkh(items[a].data[b], a == 2 && b == 3 ? 9 : 0);
    start();
    queue_rows = '{'{4{0}}, '{4{0}}, '{4{0}}};
    queue_rows[q.pop_front()][q.pop_front()+1] = 9;
    foreach (queue_rows[a, b]) `checkh(queue_rows[a][b], a == 1 && b == 3 ? 9 : 0);
    start();
    assoc_rows[1] = '{4{0}};
    assoc_rows[2] = '{4{0}};
    assoc_rows[q.pop_front()][q.pop_front()+1] = 9;
    foreach (assoc_rows[a, b]) `checkh(assoc_rows[a][b], a == 1 && b == 3 ? 9 : 0);

    // Reads, evaluated only where reached, also beside an operand left in place
    foreach (rows[a, b]) rows[a][b] = 10 * a + b;
    foreach (queue_elems[a]) queue_elems[a] = 10 * a;
    q = '{1, 2, 3, 4};
    result = rows[q.pop_front()][q.pop_front()+1];
    `checkh(result, 13);
    `checkh(q.size(), 2);
    if (q.size() == 0 && rows[q.pop_front()][q.pop_front()] == 0) $stop;
    `checkh(q.size(), 2);
    result = q.size() == 2 ? 5 : rows[q.pop_front()][q.pop_front()];
    `checkh(result, 5);
    `checkh(q.size(), 2);
    q = '{1, 2};
    result = q.pop_front() + queue_elems[q.pop_front()];
    `checkh(result, 21);
    q = '{1, 2};
    queue_elems[q.pop_front()] = q.pop_front();
    `checkh(queue_elems[2], 1);

    // What is read is not changed by a later operand
    foreach (rows[a, b]) rows[a][b] = 10 * a + b;
    q = '{1};
    result = rows[q.pop_front()][2] + clear(5);
    `checkh(result, 17);
    foreach (rows[a, b]) rows[a][b] = 10 * a + b;
    q = '{1, 2};
    result = join_values(rows[q.pop_front()][q.pop_front()], clear(5));
    `checkh(result, 1205);
    foreach (queue_rows[a, b]) queue_rows[a][b] = 10 * a + b;
    q = '{2};
    result = join_values(queue_rows[q.pop_front()][1], clear(5));
    `checkh(result, 2105);
    foreach (queue_rows[a, b]) queue_rows[a][b] = 10 * a + b;
    q = '{2};
    calls = 0;
    result = join_values(queue_rows[q.pop_front()][calls], same(7));
    `checkh(result, 2007);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
