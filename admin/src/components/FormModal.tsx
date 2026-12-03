import { Form, Modal, type FormInstance } from 'antd'
import { useState, type ReactNode } from 'react'
import { showError } from '../lib/feedback'
import { focusFirstField } from '../lib/focus'

/**
 * Forma bilan modal: validatsiya, saqlash holati va backend field xatolarini formaga joylash.
 * onSubmit xato tashlasa modal ochiq qoladi.
 */
export function FormModal<V extends object = Record<string, unknown>>({
  open,
  title,
  onClose,
  onSubmit,
  initialValues,
  children,
  width = 560,
  okText = 'Saqlash',
  okDanger,
}: {
  open: boolean
  title: ReactNode
  onClose: () => void
  onSubmit: (values: V, form: FormInstance<V>) => Promise<unknown>
  initialValues?: Partial<V>
  children: ReactNode | ((form: FormInstance<V>) => ReactNode)
  width?: number
  okText?: string
  okDanger?: boolean
}) {
  const [form] = Form.useForm<V>()
  const [saving, setSaving] = useState(false)

  const handleOk = async () => {
    let values: V
    try {
      values = await form.validateFields()
    } catch {
      return
    }
    setSaving(true)
    try {
      await onSubmit(values, form)
      onClose()
    } catch (e) {
      showError(e, form)
    } finally {
      setSaving(false)
    }
  }

  return (
    <Modal
      open={open}
      title={title}
      onCancel={onClose}
      onOk={handleOk}
      okText={okText}
      cancelText="Bekor"
      okButtonProps={{ danger: okDanger }}
      confirmLoading={saving}
      width={width}
      afterOpenChange={focusFirstField}
      destroyOnHidden
      maskClosable={false}
    >
      {open && (
        <Form form={form} layout="vertical" initialValues={initialValues} preserve={false} onFinish={handleOk}>
          {typeof children === 'function' ? children(form) : children}
          <button type="submit" hidden />
        </Form>
      )}
    </Modal>
  )
}
