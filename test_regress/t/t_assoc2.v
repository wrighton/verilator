// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Key;
endclass

module t (
    input clk
);

  integer cyc = 0;

  int imap[int];

  // associative array of an associative array
  logic [31:0] a[logic [31:0]][logic [63:0]];

  initial begin
    // Index types need only be equivalent (IEEE 1800-2023 6.22.2, 7.9.9)
    typedef string idx_t;
    int src[string];
    int dst[idx_t];
    src["a"] = 7;
    dst = src;
    `checkh(dst["a"], 7);
  end

  initial begin
    // A class index type is equivalent to itself
    typedef Key key_t;
    Key k;
    int src[Key];
    int dst[key_t];
    k = new;
    src[k] = 4;
    dst = src;
    `checkh(dst[k], 4);
  end

  initial begin
    // Index types differing only in signedness are accepted
    int src[int];
    int dst[bit [31:0]];
    src[5] = 9;
    dst = src;
    `checkh(dst[5], 9);
  end

  initial begin
    // ... also under unpacked arrays, which are copied element by element
    typedef int sint_t[integer];
    typedef int uint_t[integer unsigned];
    sint_t src[2][2];
    uint_t dst[2][2];
    integer unsigned k;
    src[1][1][-1] = 1;
    src[1][1][5] = 2;
    dst = src;
    `checkh(dst[1][1].first(k), 1);
    `checkh(k, 5);
  end

  initial begin
    // Equal index types under associative, dynamic and queue arrays
    typedef int map_t[time signed];
    map_t srcA[byte];
    map_t dstA[byte];
    map_t srcD[];
    map_t dstD[];
    map_t srcQ[$];
    map_t dstQ[$];
    time signed k;
    srcA[1][-1] = 1;
    srcA[1][5] = 2;
    dstA = srcA;
    `checkh(dstA[1].first(k), 1);
    `checkh(k, -1);
    srcD = new[1];
    srcD[0] = srcA[1];
    dstD = srcD;
    `checkh(dstD[0].first(k), 1);
    `checkh(k, -1);
    srcQ.push_back(srcA[1]);
    dstQ = srcQ;
    `checkh(dstQ[0].first(k), 1);
    `checkh(k, -1);
    `checkh(count_maps(srcA), 1);
  end

  initial begin
    // ... also copied back from an output argument into an unpacked array
    typedef int sint_t[integer];
    sint_t dst[2];
    integer k;
    fill_maps(dst);
    `checkh(dst[0].first(k), 1);
    `checkh(k, -1);
  end

  initial begin
    // ... also from an output queue
    typedef int sint_t[integer];
    sint_t dst[2];
    integer k;
    fill_queue(dst);
    `checkh(dst[0].first(k), 1);
    `checkh(k, -1);
  end

  initial begin
    // Index types of a subroutine argument not under an associative, dynamic or queue array
    // that are not equivalent are accepted for subroutine arguments as an extension
    int src[int];
    int other[integer];
    src[-1] = 1;
    src[5] = 2;
    other[3] = 4;
    `checkh(count_unsigned(src), 2);
    `checkh(count_unsigned_integer(other), 1);
  end

  initial begin
    // ... or under one, if they differ other than only in signedness
    int src[$][integer];
    int m[integer];
    m[3] = 4;
    src.push_back(m);
    `checkh(count_int_maps(src), 1);
  end

  initial begin
    // ... also copied from a queue into an unpacked array
    typedef int sint_t[integer];
    typedef int uint_t[integer unsigned];
    uint_t src[$];
    sint_t dst[2];
    uint_t m;
    integer k;
    m[-1] = 1;
    m[5] = 2;
    src.push_back(m);
    src.push_back(m);
    dst = src;
    `checkh(dst[0].first(k), 1);
    `checkh(k, -1);
  end

  initial begin
    // Entries copied one by one convert their keys
    int src[byte][integer];
    int dst[byte][integer unsigned];
    integer unsigned k;
    src[1][-1] = 1;
    src[1][5] = 2;
    foreach (src[i, j]) dst[i][j] = src[i][j];
    `checkh(dst[1].first(k), 1);
    `checkh(k, 5);
  end

  typedef int umap_t[integer unsigned];
  task automatic fill_maps(output umap_t maps[]);
    maps = new[2];
    maps[0][-1] = 1;
    maps[0][5] = 2;
  endtask

  task automatic fill_queue(output umap_t maps[$]);
    umap_t m;
    m[-1] = 1;
    m[5] = 2;
    maps.push_back(m);
    maps.push_back(m);
  endtask
  function automatic int count_unsigned(int m[int unsigned]);
    return m.num();
  endfunction
  function automatic int count_unsigned_integer(int m[int]);
    return m.num();
  endfunction
  function automatic int count_int_maps(int maps[$][int]);
    return maps.size();
  endfunction

  typedef int tmap_t[time signed];
  function automatic int count_maps(tmap_t maps[byte]);
    return maps.size();
  endfunction

  task static disp();
    int i = 60;
    imap[i++] = 600;
    imap[i++] = 601;
    foreach (imap[k]) $display("imap[%0d] = %0d", k, imap[k]);
  endtask

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 1) begin
      a[5][8] = 8;
      a[5][9] = 9;
      imap[10] = 100;
      imap[11] = 101;
    end
    else if (cyc == 2) begin
      `checkh(a[5][8], 8);
      `checkh(a[5][9], 9);
      disp();
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
