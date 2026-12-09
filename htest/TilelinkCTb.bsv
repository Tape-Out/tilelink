package TilelinkCTb;

import TilelinkCfg::*;
import StmtFSM::*;
import ConfigReg::*;
import RegIf::*;
import TlCodec::*;
import Tilelink::*;
import TilelinkC::*;

(* synthesize *)
module mkTilelinkCTb(Empty);
  TlcDirIfc#(4, DW) dir <- mkTlcDirectory;

  // BVI signature verification
  TlulMgrPins tmStub = interface TlulMgrPins;
    method Bit#(1) a_valid = 0; method Bit#(3) a_opcode = 0; method Bit#(3) a_param = 0;
    method Bit#(2) a_size = 0; method Bit#(4) a_source = 0; method Bit#(32) a_address = 0;
    method Bit#(4) a_mask = 0; method Bit#(32) a_data = 0; method Bit#(1) a_corrupt = 0;
    method Bit#(1) d_ready = 1;
    method Action a_ready(Bit#(1) v); noAction; endmethod
    method Action d_valid(Bit#(1) v); noAction; endmethod
    method Action d_opcode(Bit#(3) v); noAction; endmethod
    method Action d_param(Bit#(2) v); noAction; endmethod
    method Action d_size(Bit#(2) v); noAction; endmethod
    method Action d_source(Bit#(4) v); noAction; endmethod
    method Action d_sink(Bit#(1) v); noAction; endmethod
    method Action d_denied(Bit#(1) v); noAction; endmethod
    method Action d_data(Bit#(32) v); noAction; endmethod
    method Action d_corrupt(Bit#(1) v); noAction; endmethod
  endinterface;
  RegManager#(32, 32) _tmgr <- mkTlulMgr(tmStub);

  TlulTgtPins ttStub = interface TlulTgtPins;
    method Action a_valid(Bit#(1) v); noAction; endmethod
    method Action a_opcode(Bit#(3) v); noAction; endmethod
    method Action a_param(Bit#(3) v); noAction; endmethod
    method Action a_size(Bit#(2) v); noAction; endmethod
    method Action a_source(Bit#(4) v); noAction; endmethod
    method Action a_address(Bit#(32) v); noAction; endmethod
    method Action a_mask(Bit#(4) v); noAction; endmethod
    method Action a_data(Bit#(32) v); noAction; endmethod
    method Action a_corrupt(Bit#(1) v); noAction; endmethod
    method Action d_ready(Bit#(1) v); noAction; endmethod
    method Bit#(1) a_ready = 0; method Bit#(1) d_valid = 0; method Bit#(3) d_opcode = 0;
    method Bit#(2) d_param = 0; method Bit#(2) d_size = 0; method Bit#(4) d_source = 0;
    method Bit#(1) d_sink = 0; method Bit#(1) d_denied = 0; method Bit#(32) d_data = 0;
    method Bit#(1) d_corrupt = 0;
  endinterface;
  RegTarget#(32, 32) _ttgt <- mkTlulTgtAdopt(ttStub);

  Bit#(39) cwGood = otSecdedEnc32(32'h12345678);
  Bit#(39) cwBad1 = cwGood ^ 39'h0000000010;
  Bit#(39) cwBad2 = cwBad1 ^ 39'h1000000000;

  Reg#(Bit#(16)) wdCyc <- mkConfigReg(0);
  rule watchdog;
    wdCyc <= wdCyc + 1;
    if (wdCyc > 500) begin $display("FAIL TIMEOUT TilelinkCTb"); $finish(1); end
  endrule

  mkAutoFSM(seq
    if (!otSecdedCheck32(cwGood) || otSecdedCheck32(cwBad1) || otSecdedCheck32(cwBad2) ||
        !mubi4IsTrue(mubi4True) || mubi4IsTrue(mubi4False)) action
      $display("FAIL OpenTitan SECDED / MuBi4"); $finish(1);
    endaction
    // Src 0 acquires line 1 with ToT (param 0)
    action dir.acquire(True, 2'd1, 3'd6, 3'd0, 1'b0); endaction
    await(dir.grantValid);
    if (dir.grantParam != permT) action $display("FAIL grant0"); $finish(1); endaction
    action dir.grantAck; endaction
    if (dir.lineState(2'd1, 1'b0) != permT) action $display("FAIL state0"); $finish(1); endaction
    // Src 0 releases dirty data 0xFACE1234
    action dir.releaseLine(True, 2'd1, 1'b0, 'hFACE1234); endaction
    // Src 0 re-acquires ToT then Src 1 acquires -> triggers Probe to Src 0
    action dir.acquire(True, 2'd1, 3'd6, 3'd0, 1'b0); endaction
    await(dir.grantValid);
    action dir.grantAck; endaction
    action dir.acquire(True, 2'd1, 3'd6, 3'd0, 1'b1); endaction
    await(dir.probeValid);
    if (dir.probeTarget != 1'b0) action $display("FAIL probeTarget"); $finish(1); endaction
    action dir.probeAck(1'b0, 3'd2); endaction // toN
    await(dir.grantValid);
    if (dir.grantData[31:0] != 32'hFACE1234) action $display("FAIL release/grant data=%h", dir.grantData); $finish(1); endaction
    action dir.grantAck; endaction
    $display("PASS TilelinkCTb");
  endseq);
endmodule

endpackage
