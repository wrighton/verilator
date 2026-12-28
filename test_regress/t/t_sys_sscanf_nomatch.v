// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define STRINGIFY(x) `"x`"
// verilog_format: on

// Only the destinations that $sscanf and $fscanf matched are written
interface Ifc;
  int x;
endinterface

module t;
  class Cls;
    int x;
  endclass
  class Loader;
    int address;
    logic [31:0] mem[8];
    // The usual loop to load a memory, with the address in a member
    task automatic load_member(string filename);
      int file;
      file = $fopen(filename, "r");
      while (!$feof(file)) void'($fscanf(file, "%h %h\n", address, mem[address]));
      $fclose(file);
    endtask
    // With the address in a local variable
    task automatic load_local(string filename);
      int file;
      int local_address;
      file = $fopen(filename, "r");
      while (!$feof(file)) void'($fscanf(file, "%h %h\n", local_address, mem[local_address]));
      $fclose(file);
    endtask
  endclass
  typedef struct packed {
    logic [7:0] high;
    logic [23:0] low;
  } pair_t;

  logic [31:0] w32;
  logic [95:0] w96;
  pair_t pair;
  int arr[4];
  logic [3:0][7:0] elements;
  int queue[$];
  int other_queue[$] = '{1, 2};
  string text;
  int assoc[int];
  int nested[int][int];
  string strs[2];
  real reals[2];
  Cls c = new;
  Cls handles[$];
  Ifc ifc ();
  virtual Ifc vif = ifc;
  Loader loader = new;
  logic [31:0] mem[8];
  int address;
  int code;
  int i;
  int calls = 0;
  int fd;
  string filename;
  string lines[3];

  function automatic int next();
    ++calls;
    return calls;
  endfunction

  // No latch, though the part is only written on a match
  logic [31:0] comb_in = "12  ";
  logic [15:0] comb_out;
  always_comb void'($sscanf(comb_in, "%h", comb_out[15:8]));
  assign comb_out[7:0] = 8'h55;

  initial begin
    // Nothing matches
    w32 = '1;
    code = $sscanf("qq", "%h", w32[19:4]);
    `checkh(code, 0);
    `checkh(w32, '1);
    pair = '1;
    code = $sscanf("qq", "%h", pair.low);
    `checkh(pair, '1);
    w96 = '1;
    code = $sscanf("qq", "%h", w96);
    `checkh(w96, '1);
    code = $sscanf("abcd", "%z", w96);  // Too short
    `checkh(w96, '1);
    code = $sscanf("", "%h", w96[71:0]);
    `checkh(code, -1);
    `checkh(w96, '1);
    arr = '{9, 9, 9, 9};
    code = $sscanf("qq", "%d", arr[1]);
    `checkh(arr[1], 9);
    queue = '{9, 9};
    code = $sscanf("qq", "%d", queue[1]);
    `checkh(queue[1], 9);
    assoc[5] = 9;
    code = $sscanf("qq", "%d", assoc[5]);
    `checkh(assoc[5], 9);
    c.x = 9;
    code = $sscanf("qq", "%d", c.x);
    `checkh(c.x, 9);
    handles.push_back(c);
    code = $sscanf("7 qq", "%d %d", i, handles[0].x);
    `checkh(code, 1);
    `checkh(c.x, 9);
    vif.x = 9;
    code = $sscanf("qq", "%d", vif.x);
    `checkh(vif.x, 9);

    // Only the first
    w32 = '1;
    w96 = '1;
    code = $sscanf("12 qq", "%h %h", w32[7:0], w96[71:0]);
    `checkh(code, 1);
    `checkh(w32, 32'hffffff12);
    `checkh(w96, '1);
    strs = '{"a", "b"};
    code = $sscanf("x", "%s %s", strs[0], strs[1]);
    `checks(strs[0], "x");
    `checks(strs[1], "b");
    reals = '{1.5, 2.5};
    code = $sscanf("7.5 q", "%f %f", reals[0], reals[1]);
    if (reals[0] != 7.5 || reals[1] != 2.5) $stop;

    // All, with one that has no destination
    w32 = '1;
    w96 = '1;
    code = $sscanf("12 34 56", "%h %*h %h", w32[15:8], w96[71:0]);
    `checkh(code, 2);
    `checkh(w32, 32'hffff12ff);
    `checkh(w96, 96'hffffff000000000000000056);

    // A bad line does not get the value of the one before
    lines = '{"7", "qq", "8"};
    arr = '{9, 9, 9, 9};
    for (int k = 0; k < 3; ++k) code = $sscanf(lines[k], "%d", arr[k]);
    `checkh(arr[0], 7);
    `checkh(arr[1], 9);
    `checkh(arr[2], 8);

    // A position is evaluated after the call, so of a variable that the call wrote
    arr = '{9, 9, 9, 9};
    i = 1;
    code = $sscanf("2 5", "%d %d", i, arr[i]);
    `checkh(i, 2);
    `checkh(arr[1], 9);
    `checkh(arr[2], 5);
    i = 1;
    code = $sscanf("6 3", "%d %d", arr[i], i);
    `checkh(i, 3);
    `checkh(arr[1], 9);
    `checkh(arr[3], 6);
    elements = '1;
    i = 1;
    code = $sscanf("2 5", "%d %h", i, elements[i]);
    `checkh(elements, 32'hff05ffff);
    code = $sscanf("3 qq", "%d %d", i, arr[i]);
    `checkh(code, 1);
    `checkh(arr[3], 6);

    // One with side effects is evaluated once, also without a match
    code = $sscanf("3 4", "%d %d", arr[next()], arr[next()]);
    `checkh(calls, 2);
    `checkh(arr[1], 3);
    `checkh(arr[2], 4);
    code = $sscanf("qq", "%d", arr[next()]);
    `checkh(calls, 3);
    `checkh(arr[3], 6);
    queue = '{0, 1, 2, 3};
    code = $sscanf("7 qq", "%d %d", arr[queue.pop_front()], arr[queue.pop_front()]);
    `checkh(code, 1);
    `checkh(queue.size(), 2);
    `checkh(arr[0], 7);
    `checkh(arr[1], 3);
    code = $sscanf("qq", "%d", handles[queue.pop_back() - 3].x);
    `checkh(queue.size(), 1);
    queue = '{0, 1, 2, 3};
    text = "abc";
    code = $sscanf("7 qq", "%d %d", arr[queue.pop_front()], text[queue.pop_front()]);
    `checkh(queue.size(), 2);
    code = $sscanf("qq", "%d", arr[queue.pop_front()+:2]);
    `checkh(queue.size(), 1);
    queue = '{0, 1};
    code = $sscanf("qq", "%d", other_queue[queue.pop_front():1]);
    `checkh(queue.size(), 1);
    // Also with several, which then write and create nothing
    nested[2][1] = 9;
    queue = '{1, 2, 3};
    code = $sscanf("qq", "%d", nested[queue.pop_front()][queue.pop_front()]);
    `checkh(queue.size(), 1);
    `checkh(nested[2][1], 9);
    queue = '{1, 2, 3};
    code = $sscanf("qq", "%d", nested[queue.pop_back()][queue.pop_front()]);
    `checkh(queue.size(), 1);
    `checkh(nested.num(), 1);
    `checkh(nested[2].num(), 1);
    nested.delete();
    // The order of several is the same without a match, here the last first
    queue = '{0, 2, 3};
    code = $sscanf("5", "%d", nested[queue.pop_front()][queue.size() == 2 ? queue.pop_front() : 1]);
    `checkh(queue.size(), 2);
    `checkh(nested[0][1], 5);
    queue = '{0, 2, 3};
    code = $sscanf("qq", "%d", nested[queue.pop_front()][queue.size() == 2 ? queue.pop_front() : 1]);
    `checkh(queue.size(), 2);
    if (text != "abc") $stop;

    // From a file
    filename = {`STRINGIFY(`TEST_OBJ_DIR), "/lines.dat"};
    fd = $fopen(filename, "w");
    $fwrite(fd, "12 qq\n");
    $fclose(fd);
    fd = $fopen(filename, "r");
    w32 = '1;
    code = $fscanf(fd, "%h %h", w32[7:0], w32[23:16]);
    `checkh(code, 1);
    `checkh(w32, 32'hffffff12);
    $fclose(fd);

    // Load a memory
    filename = {`STRINGIFY(`TEST_OBJ_DIR), "/mem.dat"};
    fd = $fopen(filename, "w");
    for (int k = 0; k < 8; ++k) $fwrite(fd, "%0h %0h\n", (k * 3) % 8, 256 + k);
    $fclose(fd);
    fd = $fopen(filename, "r");
    while (!$feof(fd)) code = $fscanf(fd, "%h %h\n", address, mem[address]);
    $fclose(fd);
    for (int k = 0; k < 8; ++k) `checkh(mem[(k*3)%8], 256 + k);
    loader.load_member(filename);
    for (int k = 0; k < 8; ++k) `checkh(loader.mem[(k*3)%8], 256 + k);
    foreach (loader.mem[k]) loader.mem[k] = 0;
    loader.load_local(filename);
    for (int k = 0; k < 8; ++k) `checkh(loader.mem[(k*3)%8], 256 + k);

    #1;
    `checkh(comb_out, 16'h1255);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
