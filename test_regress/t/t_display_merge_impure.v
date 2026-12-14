// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A display reads what an argument or file descriptor of an earlier display writes
module t;
  initial begin
    int ai[int];
    int as[string];
    int ad[int];
    int fds[$];
    int q[$];
    int q2[$];
    int k;
    string key;
    ai[1] = 10;
    ai[2] = 20;
    as["a"] = 1;
    as["b"] = 2;
    ad[1] = 0;
    ad[3] = 0;
    ad[5] = 0;
    fds = '{1, 1};
    q = '{7, 8, 9};
    q2 = '{1, 2};
    // As the first argument
    $display("%0d", ai.first(k));
    $display("k=%0d", k);
    // As a later argument, after other non-constant ones
    $display("%0d %0d %0d", ai.num(), ai.sum, ai.next(k));
    $display("k=%0d", k);
    void'(as.first(key));
    $display("before=<%s>", key);
    $display("next=%0d,%0d,%0d", as.num(), as.sum(), as.next(key));
    $display("key=<%s>", key);
    $display("%0d", q.pop_front());
    $display("size=%0d", q.size());
    // As an argument after others
    $display("%0d %0d %0d", q2.size(), ai.num(), q.pop_front());
    $display("size=%0d", q.size());
    // As an argument before others
    $display("%0d %0d", q.pop_back(), ai.sum);
    $display("size=%0d", q.size());
    $display("%0d %0d", ai.first(k), ai.num());
    $display("k=%0d", k);
    // As a file descriptor
    k = 1;
    $fdisplay(unsigned'(ad.next(k)), "A");
    $fdisplay(unsigned'(ad.next(k)), "B");
    $display("k=%0d", k);
    k = 1;
    $fdisplay(($sformatf("%0d", ad.next(k)) == "1") ? 1 : 32'h8000_0001, "E");
    $fdisplay(($sformatf("%0d", ad.next(k)) == "1") ? 1 : 32'h8000_0001, "F");
    $display("k=%0d", k);
    $fwrite(fds.pop_front(), "C\n");
    $fwrite(fds.pop_front(), "D\n");
    $display("fds=%0d", fds.size());
    // Nested in an argument
    k = 0;
    $display("%0d", $sformatf("%0d", ai.first(k)) == "1");
    $display("k=%0d", k);
    $display("%0d", ($sformatf("%0d", q2.pop_front()) == "1") ? 7 : 8);
    $display("size=%0d", q2.size());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
