@testable import DataFeature
import Testing

@Test @MainActor func modernAILearningGuideSeparatesAttentionAndEncoderDecoderRoutes() {
    let title = ModernAILearningGuideView.attentionRouteTitle
    #expect(title.contains("缩放点积"))
    #expect(title.contains("输入投影与多头"))
    #expect(title.contains("单位置编码器块"))
    #expect(title.contains("全序列多层编码器栈"))
    #expect(!title.contains("编码器—解码器"))
    #expect(ModernAILearningGuideView.attentionRouteDetail.contains("固定参数的前向计算"))
    let encoderDecoderTitle = ModernAILearningGuideView.encoderDecoderRouteTitle
    let encoderDecoderDetail = ModernAILearningGuideView.encoderDecoderRouteDetail
    #expect(encoderDecoderTitle.contains("第 5 步：编码器—解码器"))
    #expect(encoderDecoderDetail.contains("因果自注意力"))
    #expect(encoderDecoderDetail.contains("交叉注意力读取编码器输出"))
    #expect(encoderDecoderDetail.contains("不进行文字分词"))
    #expect(encoderDecoderDetail.contains("模型训练"))
    #expect(encoderDecoderDetail.contains("文本生成"))
}

@Test @MainActor func attentionPracticeExplainsHowItsTableRelatesToTheDefaultSingleQuery() {
    let detail = ModernAILearningGuideView.attentionPracticeDetail
    #expect(detail.contains("4 行、2 个数值列"))
    #expect(detail.contains("不是自然语言词元或训练得到的嵌入"))
    #expect(detail.contains("默认单查询 Q/K/V 使用独立手工输入"))
    #expect(detail.contains("由输入投影（自注意力）"))
    #expect(detail.contains("选择数值列并载入为输入矩阵 X"))
}

@Test func attentionLearningPathStepTracksTheSelectedCalculationMode() {
    #expect(AttentionLearningPathStep(mode: .single, showsEncoderBlock: false) == .scaledDotProduct)
    #expect(AttentionLearningPathStep(mode: .multiple, showsEncoderBlock: false) == .scaledDotProduct)
    #expect(AttentionLearningPathStep(mode: .projected, showsEncoderBlock: false) == .inputProjectionAndMultiHead)
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: false) == .inputProjectionAndMultiHead)
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: true) == .encoderBlock)
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: true, hasEncoderStackConfiguration: true) == .encoderBlock)
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: false, hasEncoderStackConfiguration: true) == .encoderStack)
}

@Test func attentionLearningPathStepExplainsEachStageInChinese() {
    #expect(AttentionLearningPathStep.heading == "Attention 面板当前步骤")
    #expect(AttentionLearningPathStep(mode: .single, showsEncoderBlock: false).description.contains("缩放点积注意力"))
    #expect(AttentionLearningPathStep(mode: .projected, showsEncoderBlock: false).description.contains("输入投影与多头组合"))
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: true).description.contains("简化编码器块"))
    #expect(AttentionLearningPathStep(mode: .multiHead, showsEncoderBlock: false, hasEncoderStackConfiguration: true).description.contains("全序列多层编码器栈"))
}
