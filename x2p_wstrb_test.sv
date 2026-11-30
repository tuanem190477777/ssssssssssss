`ifndef X2P_WSTRB_TEST_SV
`define X2P_WSTRB_TEST_SV

class x2p_wstrb_test extends x2p_directed_test_base;
  `uvm_component_utils(x2p_wstrb_test)

  function new(string name = "x2p_wstrb_test", uvm_component parent = null);
    super.new(name, parent);
    expected_axi = 92;
    expected_apb = 156;
  endfunction

  virtual task run_sequence();
    x2p_wstrb_seq seq;
    int unsigned skip_zero_strobe_words;

    if (!$value$plusargs("X2P_SKIP_ZERO_STROBE_WORDS=%d", skip_zero_strobe_words) ||
        skip_zero_strobe_words > 1)
      `uvm_fatal("X2P_STROBE_POLICY",
                 "Set +X2P_SKIP_ZERO_STROBE_WORDS=0 (issue) or =1 (skip), per DUT spec")
    env.scb.set_zero_strobe_policy(skip_zero_strobe_words == 1);
    if (skip_zero_strobe_words == 1)
      expected_apb -= 10;

    seq = x2p_wstrb_seq::type_id::create("seq");
    seq.start(env.axi_env.axi_system_env.master[0].sequencer);
  endtask
endclass

`endif
